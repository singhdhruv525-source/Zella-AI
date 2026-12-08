-- Zella Voice: a verification document is decided by a second person (ADMIN_GAPS #3, gaps-A V-1; SEC-18, separation of
-- duties) and a regulated industry's document needs two different reviewers to be verified (owner decision B3).
-- Before: the admin who uploaded a document in setup (uploaded_by) could verify it, so one person could create a
-- business, upload a fake ID and verify it. Neither zella_admin_document_decide nor the older edge action
-- document_review (owner-provision-business, a direct service role update) compared the reviewer with the uploader.
-- Now:
--   trigger zella_document_review_guard_trg (before update of status, first_verified_by on
--     business_verification_documents) is the rule for every path, the old edge action included:
--     a decision (status becoming verified or rejected, or a verified or rejected document decided again with the same
--     status, as the old edge action writes it) needs a recorded reviewer (REVIEWER_REQUIRED) who isn't the uploader
--     (SECOND_PERSON_REQUIRED); the update that only records a first approval is not a decision; a first approval can't be the uploader's either; verifying a document of a
--     business whose industry is regulated needs a first approval by someone else (SECOND_REVIEWER_REQUIRED); a
--     rejection on any path clears a first approval, rejected to rejected included (never in the update that records it).
--   business_verification_documents.first_verified_by, first_verified_at: the first approval of a regulated
--     document (null otherwise). A rejection clears it, so verifying again starts over with two people.
--   zella_admin_document_decide: refuses the uploader (SECOND_PERSON_REQUIRED, after the STALE and REPLACED checks,
--     under the row lock). For a regulated industry, the first "verify" records the first approval (status unchanged,
--     audited business.document_first_approved, answer awaiting_second_review: true); the same person again is
--     SECOND_REVIEWER_REQUIRED; a different person verifies it (business.document_verified names both). A rejection
--     needs one person (it is the safe direction) and clears a first approval, also on a rejected document that holds
--     one (NO_CHANGE only when there is nothing to clear). Unregulated industries: one reviewer
--     who isn't the uploader, as before otherwise.
-- "Regulated" is industries.regulated (sql/zella_industry_launch_gate.sql or claude/admin-industries-page's
-- sql/zella_admin_industries.sql adds it; either must be applied first). Not built here: the 1 business day target
-- and its alert (B3), and showing a first approval in the documents list (the decision's answer says it).
-- Who can do what after it: unchanged (businesses.manage and two step sign in for the desk; the old edge action keeps
-- its permission); fewer decisions are allowed.
-- Needs sql/zella_admin_documents.sql (zella_admin_document_decide must be exactly that file's version, or this
-- file's; VERSION_MISMATCH otherwise, nothing changes). Safe to run twice. Needs the owner's approval before it is
-- applied to production (NN-4).
-- Verify: an admin deciding a document they uploaded gets SECOND_PERSON_REQUIRED.
-- Rollback: sql/rollback/zella_document_second_person_rollback.sql. Tests: tests/document_second_person/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local client_min_messages = warning;

do $$
declare d text;
begin
  if to_regprocedure('public.zella_admin_document_decide(uuid,text,text,jsonb,text)') is null then
    raise exception 'VERSION_MISMATCH: zella_admin_document_decide is missing (apply sql/zella_admin_documents.sql first)';
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'regulated') then
    raise exception 'VERSION_MISMATCH: industries.regulated is missing (apply sql/zella_industry_launch_gate.sql first)';
  end if;
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  d := md5(pg_get_functiondef('public.zella_admin_document_decide(uuid,text,text,jsonb,text)'::regprocedure));
  if d not in ('996f7dd1e4adf81b19446003d5b67a3a', 'a91572606518f0365ddf377b2c4fd9e8') then
    raise exception 'VERSION_MISMATCH: zella_admin_document_decide is not sql/zella_admin_documents.sql''s version (996f7dd1...) nor this file''s';
  end if;
  if d = '996f7dd1e4adf81b19446003d5b67a3a' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_document_second_person', 'public.zella_admin_document_decide(uuid,text,text,jsonb,text)',
            pg_get_functiondef('public.zella_admin_document_decide(uuid,text,text,jsonb,text)'::regprocedure), d)
    on conflict (migration, signature) do nothing;
  end if;
end $$;

alter table public.business_verification_documents add column if not exists first_verified_by uuid;
alter table public.business_verification_documents add column if not exists first_verified_at timestamptz;

-- ---- the rule, for every path that writes a decision
create or replace function public.zella_document_review_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.first_verified_by is distinct from old.first_verified_by and new.first_verified_by is not null
     and new.first_verified_by = old.uploaded_by then
    raise exception 'SECOND_PERSON_REQUIRED';
  end if;
  -- a decision: status becoming verified or rejected, or a verified or rejected document decided again (the old edge
  -- action writes status and reviewed_by even when the status stays). The one exception is the update that records a
  -- first approval and nothing else (the desk on a rejected regulated document: status and reviewer unchanged)
  if new.status in ('verified', 'rejected')
     and (new.status is distinct from old.status
          or not (new.first_verified_by is not null and new.first_verified_by is distinct from old.first_verified_by
                  and new.reviewed_by is not distinct from old.reviewed_by)) then
    if new.reviewed_by is null then raise exception 'REVIEWER_REQUIRED'; end if;
    if new.reviewed_by = old.uploaded_by then raise exception 'SECOND_PERSON_REQUIRED'; end if;
    if new.status = 'verified'
       and exists (select 1 from public.businesses b join public.industries i on i.id = b.industry_id where b.id = new.business_id and i.regulated)
       and (new.first_verified_by is null or new.first_verified_by = new.reviewed_by) then
      raise exception 'SECOND_REVIEWER_REQUIRED';
    end if;
  end if;
  -- a rejection by any writer (the desk or the old edge action), rejected to rejected included, clears a first
  -- approval: verifying again needs two new approvals (B3). Not the update that records the approval itself (a first
  -- approval on a rejected document keeps its status).
  if new.status = 'rejected'
     and not (new.first_verified_by is not null and new.first_verified_by is distinct from old.first_verified_by) then
    new.first_verified_by := null; new.first_verified_at := null;
  end if;
  return new;
end $$;
revoke all on function public.zella_document_review_guard() from public, anon, authenticated;
drop trigger if exists zella_document_review_guard_trg on public.business_verification_documents;
create trigger zella_document_review_guard_trg before update of status, first_verified_by on public.business_verification_documents
  for each row execute function public.zella_document_review_guard();

-- ---- the Verification desk's decision
create or replace function public.zella_admin_document_decide(p_document_id uuid, p_decision text, p_reason text,
  p_checks jsonb, p_expected_status text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_checks jsonb := coalesce(p_checks, '{}'::jsonb);
  v_new text;
  v_regulated boolean;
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
  -- a rejection of a rejected document still runs when it holds a first approval, so the approval is cleared
  if d.status = v_new and not (v_new = 'rejected' and d.first_verified_by is not null) then raise exception 'NO_CHANGE'; end if;
  -- zella_document_second_person: never the person who uploaded it (SEC-18)
  if d.uploaded_by = v_actor then raise exception 'SECOND_PERSON_REQUIRED'; end if;

  select coalesce(i.regulated, false) into v_regulated
    from public.businesses b left join public.industries i on i.id = b.industry_id where b.id = d.business_id;
  if v_new = 'verified' and coalesce(v_regulated, false) then
    if d.first_verified_by = v_actor then raise exception 'SECOND_REVIEWER_REQUIRED'; end if;
    if d.first_verified_by is null then
      -- a regulated industry: this is the first of two approvals (B3); the document keeps its status
      update public.business_verification_documents
         set first_verified_by = v_actor, first_verified_at = now(),
             review_checks = case when v_checks = '{}'::jsonb then null else v_checks end, updated_at = now()
       where id = d.id
      returning * into v_after;
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
      values (d.business_id, v_actor, 'business.document_first_approved', 'verification_document', d.id,
              jsonb_build_object('status', d.status, 'checks', d.review_checks),
              jsonb_build_object('status', d.status, 'kind', d.kind, 'reason', v_reason, 'checks', v_after.review_checks));
      return jsonb_build_object('id', v_after.id, 'business_id', v_after.business_id, 'kind', v_after.kind, 'status', v_after.status,
                                'before', d.status, 'review_note', v_after.review_note, 'review_checks', v_after.review_checks,
                                'reviewed_at', v_after.reviewed_at, 'awaiting_second_review', true, 'first_verified_at', v_after.first_verified_at);
    end if;
  end if;

  update public.business_verification_documents
     set status = v_new, review_note = v_reason, review_checks = case when v_checks = '{}'::jsonb then null else v_checks end,
         reviewed_by = v_actor, reviewed_at = now(), updated_at = now(),
         first_verified_by = case when v_new = 'rejected' then null else first_verified_by end,
         first_verified_at = case when v_new = 'rejected' then null else first_verified_at end
   where id = d.id
  returning * into v_after;

  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (d.business_id, v_actor, 'business.document_' || v_new, 'verification_document', d.id,
          jsonb_build_object('status', d.status, 'review_note', d.review_note, 'checks', d.review_checks),
          jsonb_build_object('status', v_new, 'kind', d.kind, 'reason', v_reason, 'checks', v_after.review_checks)
          || case when v_new = 'verified' and d.first_verified_by is not null
                  then jsonb_build_object('first_verified_by', d.first_verified_by) else '{}'::jsonb end);

  return jsonb_build_object('id', v_after.id, 'business_id', v_after.business_id, 'kind', v_after.kind, 'status', v_after.status,
                            'before', d.status, 'review_note', v_after.review_note, 'review_checks', v_after.review_checks,
                            'reviewed_at', v_after.reviewed_at, 'awaiting_second_review', false);
end $$;
revoke all on function public.zella_admin_document_decide(uuid, text, text, jsonb, text) from public, anon;
grant execute on function public.zella_admin_document_decide(uuid, text, text, jsonb, text) to authenticated, service_role;

commit;
