-- Zella Voice: the Verification desk's documents in database functions (owner controls review V1, V2 and V4; run a
-- business audit risk #9 and section 2 #6, document review only).
--   zella_admin_documents_page(p jsonb): one page of verification documents, or of businesses missing a required one,
--     with exact totals for every filter (the edge action documents_queue stopped at 200 rows and counted from a select
--     the API caps at 1,000 rows). No file contents, file paths or links: the edge action document_view keeps making
--     the 60 second signed link, audited.
--     p: { status: pending_review (default) | rejected | verified | all | missing, businessId, page (from 0),
--          size: 25 (default) | 50 | 100 }. An unknown status or a malformed businessId is refused (INVALID_INPUT);
--          another size is 25; a page past the end is the last page.
--     Answer: { status, businessId, page, size, total (rows the filter matches),
--               totals: { pending_review, verified, rejected, all, missing } (for businessId when given),
--               oldestPendingAt, rows }.
--       Document rows: id, business_id, business_name, business_status, industry_id, industry_name, identity, kind,
--         file_name, mime_type, size_bytes, status, review_note, review_checks, created_at (uploaded), reviewed_at,
--         age_seconds (since upload), last_requested_at (the business's last documents request).
--         Waiting: oldest upload first. Every other filter: newest upload first. Replaced copies are never listed.
--       Missing rows (one per business that isn't canceled and lacks a required document that is waiting or verified,
--         as missingDocuments in owner-provision-business/onboarding.ts): business_id, business_name, business_status,
--         live, industry_id, industry_name, identity, missing (kinds), created_at, age_seconds, last_requested_at.
--         Oldest business first.
--   zella_admin_document_decide(p_document_id, p_decision, p_reason, p_checks, p_expected_status): verify or reject
--     one document, only if its status is still the one the reviewer saw (STALE otherwise), under the row lock, so a
--     second reviewer never overwrites the first. verify needs name_matches, current and readable all true
--     (CHECKS_INCOMPLETE); reject needs a reason of 10 to 500 characters (REASON_REQUIRED). The checklist goes in the new
--     column review_checks, the reason in review_note, and the audit row (business.document_verified or _rejected:
--     who, which business, status, reason and checklist before and after; never file contents or paths; DB-13) is
--     written in the same transaction. The existing trigger zella_onboarding_document_rejected runs as before.
--     Error codes (DB-12): NOT_ALLOWED, MFA_REQUIRED, INVALID_INPUT, NOT_FOUND, REPLACED, STALE, NO_CHANGE,
--     CHECKS_INCOMPLETE, REASON_REQUIRED.
--     Answer: { id, business_id, kind, status, before, review_note, review_checks, reviewed_at }.
-- Who: signed in platform admins with businesses.manage and a two step sign in (zella_admin_require,
-- zella_mfa_satisfied; SEC-5, SEC-9). Not callable signed out. Business members never get either.
-- Also: business_verification_documents.review_checks (jsonb, null until a decision stores one; an object of the three
-- keys, each true or false) and the index business_verification_documents_status_idx (status, created_at, id) for the
-- page (DB-15). Nothing existing is replaced; the edge actions documents_queue and document_review keep working for
-- older web apps (DB-6).
-- Needs sql/zella_industry_identity.sql (industries.identity) and sql/zella_owner_onboarding.sql. Each function must be
-- absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Speed: tests/admin_documents/scale.sh (1,000 businesses, 20,000 documents): every read under 100 ms.
-- Needs the owner's approval before it is applied to production. Rollback: sql/rollback/zella_admin_documents_rollback.sql.
-- Tests: tests/admin_documents/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; known constant jsonb := '{
  "public.zella_admin_documents_page(jsonb)": "f594edb6f48bd4812d7a54ec7bc6b95e",
  "public.zella_admin_document_decide(uuid,text,text,jsonb,text)": "996f7dd1e4adf81b19446003d5b67a3a"
}';
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null then
    raise exception 'VERSION_MISMATCH: zella_admin_require or zella_mfa_satisfied is missing';
  end if;
  if to_regclass('public.business_verification_documents') is null or to_regclass('public.audit_logs') is null then
    raise exception 'VERSION_MISMATCH: business_verification_documents or audit_logs is missing';
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'identity') then
    raise exception 'VERSION_MISMATCH: industries.identity is missing (apply sql/zella_industry_identity.sql first)';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'business_verification_documents'
              and column_name = 'review_checks' and data_type <> 'jsonb') then
    raise exception 'VERSION_MISMATCH: business_verification_documents.review_checks exists with another type';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
        raise exception 'VERSION_MISMATCH: a different % already exists', s;
      end if;
    end if;
  end loop;
end $$;

alter table public.business_verification_documents add column if not exists review_checks jsonb;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'business_verification_documents_review_checks_check'
                  and conrelid = 'public.business_verification_documents'::regclass) then
    alter table public.business_verification_documents add constraint business_verification_documents_review_checks_check
      check (review_checks is null or (jsonb_typeof(review_checks) = 'object'
             and review_checks - array['name_matches','current','readable'] = '{}'::jsonb));
  end if;
end $$;
create index if not exists business_verification_documents_status_idx on public.business_verification_documents (status, created_at, id);

create or replace function public.zella_admin_documents_page(p jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_status text := coalesce(nullif(p ->> 'status', ''), 'pending_review');
  v_biz uuid;
  v_size int := case when p ->> 'size' in ('25','50','100') then (p ->> 'size')::int else 25 end;
  v_page int := 0;
  v_total int;
  v_totals jsonb;
  v_oldest timestamptz;
  v_rows jsonb;
begin
  perform public.zella_admin_require('businesses.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if v_status not in ('pending_review','rejected','verified','all','missing') then raise exception 'INVALID_INPUT'; end if;
  if nullif(p ->> 'businessId', '') is not null then
    if (p ->> 'businessId') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'INVALID_INPUT'; end if;
    v_biz := (p ->> 'businessId')::uuid;
  end if;
  if coalesce(p ->> 'page', '') ~ '^\d{1,9}(\.\d+)?$' then v_page := least(100000, floor((p ->> 'page')::numeric)::int); end if;

  with missing as (
    -- businesses lacking a required kind (none uploaded, or only rejected or replaced copies), canceled ones left out
    select b.id as business_id, b.created_at,
           array(select k from unnest(array['business_registration','owner_identity']) k
                  where not exists (select 1 from public.business_verification_documents d
                                     where d.business_id = b.id and d.kind = k and d.status in ('pending_review','verified'))
                  order by k) as missing
      from public.businesses b
     where b.cancelled_at is null and (v_biz is null or b.id = v_biz)
  )
  select jsonb_build_object(
           'pending_review', count(*) filter (where d.status = 'pending_review'),
           'verified', count(*) filter (where d.status = 'verified'),
           'rejected', count(*) filter (where d.status = 'rejected'),
           'all', count(*),
           'missing', (select count(*) from missing m where cardinality(m.missing) > 0)),
         min(d.created_at) filter (where d.status = 'pending_review')
    into v_totals, v_oldest
    from public.business_verification_documents d
   where d.status <> 'replaced' and (v_biz is null or d.business_id = v_biz);

  v_total := (v_totals ->> case v_status when 'pending_review' then 'pending_review' else v_status end)::int;
  v_page := least(v_page, greatest(0, ceil(v_total::numeric / v_size)::int - 1));

  if v_status = 'missing' then
    with missing as (
      -- businesses lacking a required kind (none uploaded, or only rejected or replaced copies), canceled ones left out
      select b.id as business_id, b.created_at,
             array(select k from unnest(array['business_registration','owner_identity']) k
                    where not exists (select 1 from public.business_verification_documents d
                                       where d.business_id = b.id and d.kind = k and d.status in ('pending_review','verified'))
                    order by k) as missing
        from public.businesses b
       where b.cancelled_at is null and (v_biz is null or b.id = v_biz)
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'business_id', b.id, 'business_name', b.name, 'business_status', b.onboarding_status,
             'live', coalesce(b.is_active, false) or b.onboarding_status = 'active',
             'industry_id', b.industry_id, 'industry_name', i.name, 'identity', i.identity,
             'missing', to_jsonb(m.missing), 'created_at', b.created_at,
             'age_seconds', floor(extract(epoch from now() - b.created_at))::bigint,
             'last_requested_at', (select max(a.created_at) from public.audit_logs a
                                    where a.business_id = b.id and a.action = 'business.documents_requested'))
             order by m.rn), '[]'::jsonb)
      into v_rows
      from (select zm.*, row_number() over (order by zm.created_at, zm.business_id) as rn from missing zm where cardinality(zm.missing) > 0
             order by zm.created_at, zm.business_id offset v_page * v_size limit v_size) m
      join public.businesses b on b.id = m.business_id
      left join public.industries i on i.id = b.industry_id;
  else
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', d.id, 'business_id', d.business_id, 'business_name', b.name, 'business_status', b.onboarding_status,
             'industry_id', b.industry_id, 'industry_name', i.name, 'identity', i.identity,
             'kind', d.kind, 'file_name', d.file_name, 'mime_type', d.mime_type, 'size_bytes', d.size_bytes,
             'status', d.status, 'review_note', d.review_note, 'review_checks', d.review_checks,
             'created_at', d.created_at, 'reviewed_at', d.reviewed_at,
             'age_seconds', floor(extract(epoch from now() - d.created_at))::bigint,
             'last_requested_at', (select max(a.created_at) from public.audit_logs a
                                    where a.business_id = d.business_id and a.action = 'business.documents_requested'))
             order by d.rn), '[]'::jsonb)
      into v_rows
      from (select x.*, row_number() over (order by
                     case when v_status = 'pending_review' then x.created_at end asc,
                     case when v_status = 'pending_review' then x.id end asc,
                     case when v_status <> 'pending_review' then x.created_at end desc,
                     case when v_status <> 'pending_review' then x.id end desc) as rn
              from public.business_verification_documents x
             where x.status <> 'replaced' and (v_status = 'all' or x.status = v_status) and (v_biz is null or x.business_id = v_biz)
             order by
               case when v_status = 'pending_review' then x.created_at end asc,
               case when v_status = 'pending_review' then x.id end asc,
               case when v_status <> 'pending_review' then x.created_at end desc,
               case when v_status <> 'pending_review' then x.id end desc
             offset v_page * v_size limit v_size) d
      join public.businesses b on b.id = d.business_id
      left join public.industries i on i.id = b.industry_id;
  end if;

  return jsonb_build_object('status', v_status, 'businessId', v_biz, 'page', v_page, 'size', v_size, 'total', v_total,
                            'totals', v_totals, 'oldestPendingAt', v_oldest, 'rows', v_rows);
end $$;
revoke all on function public.zella_admin_documents_page(jsonb) from public, anon;
grant execute on function public.zella_admin_documents_page(jsonb) to authenticated, service_role;

create or replace function public.zella_admin_document_decide(p_document_id uuid, p_decision text, p_reason text,
  p_checks jsonb, p_expected_status text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_checks jsonb := coalesce(p_checks, '{}'::jsonb);
  v_new text;
  d public.business_verification_documents;
  v_after public.business_verification_documents;
begin
  v_actor := public.zella_admin_require('businesses.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_document_id is null or p_decision is null or p_decision not in ('verify','reject')
     or p_expected_status is null or p_expected_status not in ('pending_review','verified','rejected') then
    raise exception 'INVALID_INPUT';
  end if;
  -- the checklist: an object of the three keys only, each true or false when given
  if jsonb_typeof(v_checks) <> 'object' or v_checks - array['name_matches','current','readable'] <> '{}'::jsonb then
    raise exception 'INVALID_INPUT';
  end if;
  if p_decision = 'verify' then
    if (v_checks -> 'name_matches' = 'true'::jsonb and v_checks -> 'current' = 'true'::jsonb and v_checks -> 'readable' = 'true'::jsonb) is not true then
      raise exception 'CHECKS_INCOMPLETE';
    end if;
    if v_reason is not null and length(v_reason) > 500 then raise exception 'INVALID_INPUT'; end if;
    v_new := 'verified';
  else
    if exists (select 1 from jsonb_each(v_checks) e where jsonb_typeof(e.value) <> 'boolean') then raise exception 'INVALID_INPUT'; end if;
    if v_reason is null or length(v_reason) not between 10 and 500 then raise exception 'REASON_REQUIRED'; end if;
    v_new := 'rejected';
  end if;

  select * into d from public.business_verification_documents where id = p_document_id for update;
  if d.id is null then raise exception 'NOT_FOUND'; end if;
  if d.status = 'replaced' then raise exception 'REPLACED'; end if;
  if d.status <> p_expected_status then raise exception 'STALE'; end if;
  if d.status = v_new then raise exception 'NO_CHANGE'; end if;

  update public.business_verification_documents
     set status = v_new, review_note = v_reason, review_checks = case when v_checks = '{}'::jsonb then null else v_checks end,
         reviewed_by = v_actor, reviewed_at = now(), updated_at = now()
   where id = d.id
  returning * into v_after;

  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (d.business_id, v_actor, 'business.document_' || v_new, 'verification_document', d.id,
          jsonb_build_object('status', d.status, 'review_note', d.review_note, 'checks', d.review_checks),
          jsonb_build_object('status', v_new, 'kind', d.kind, 'reason', v_reason, 'checks', v_after.review_checks));

  return jsonb_build_object('id', v_after.id, 'business_id', v_after.business_id, 'kind', v_after.kind, 'status', v_after.status,
                            'before', d.status, 'review_note', v_after.review_note, 'review_checks', v_after.review_checks,
                            'reviewed_at', v_after.reviewed_at);
end $$;
revoke all on function public.zella_admin_document_decide(uuid, text, text, jsonb, text) from public, anon;
grant execute on function public.zella_admin_document_decide(uuid, text, text, jsonb, text) to authenticated, service_role;

commit;
