-- Zella Voice: an opt-out wins a tie in every latest-consent lookup (owner decision D-247, 6 Dec 2026; NN-8, ARC-7).
-- WHY: zella_can_contact, zella_unsubscribe_email and zella_admin_contact_lookup take the latest contact_consents row
--   for a channel and purpose by recorded_at alone. An opt-in and an opt-out at the same moment (an import, a merge, two
--   writes in one transaction) left it to chance which one counted, so a person who opted out could be contacted.
-- WHAT (exact text edits, one rule): each of those lookups orders `recorded_at desc, (status = 'opted_out') desc`, so
--   at the same moment the opt-out is the latest state, and lets an opt-in dated in the future count only once its time
--   has come while an opt-out always counts (owner ruling on #728, option c), and never counts an opt-in a customer merge brought in dated after that merge (owner ruling on #728, option B). zella_can_contact's
--   lookup moves, unchanged otherwise, into the
--   new server-only zella_consent_latest (a customer's own rows plus its number's and address's), which the customer
--   merge also uses (ARC-7). In it an opt-in dated in the future does not count until its time, while an opt-out always
--   counts (owner ruling on #728, option c), and an opt-in whose evidence carries a merge time (merged_at, written by
--   the merge) and that is dated after it never counts (option B). zella_admin_contact_lookup reads the rows' evidence
--   for that. Every reader parses that merge time with the new server-only zella_evidence_time (NULL for a bad value,
--   never an error; the tenant specialist's probe on #728: a value a member planted made every later consent write and
--   read fail). Nothing else changes. The same rule is in zella_merge_customers
--   (sql/zella_merge_keeps_opt_out.sql), zella_claim_callbacks (sql/zella_consent_tie_callbacks.sql, after the
--   messaging safety order) and #726's form lead functions; tests/consent_tie_opt_out/run.sh checks every function.
-- zella_evidence_uuid (89a958a9; the same for an id, customers.metadata's merged_into) is created here only; its
--   rollback drops it once no function uses it.
-- zella_evidence_time (4be8b3fa) is created here, in sql/zella_consent_tie_callbacks.sql and in #726's
--   sql/zella_form_lead_match.sql, the same text: an existing one that differs stops the file (VERSION_MISMATCH); each
--   rollback drops it only once no function uses it.
-- VERSION GUARD (DB-3; main's versions only, conduct 20): production's zella_can_contact (db66f83d),
--   zella_unsubscribe_email (90e42430) and zella_admin_contact_lookup (35ca7417), each edited by exact text and checked
--   against its result; anything else VERSION_MISMATCH, nothing changes. Originals in zella_function_archive. Also
--   zella_claim_callbacks' number read (backend review on #728), so the rule holds in every deploy order: production's
--   version (f461b104) or contact window's (a02b3cdd), exact pairs, the latter to sql/zella_consent_tie_callbacks.sql's
--   own result (31f7d800), which that file then accepts as done; live switches' version alone is refused. Live switches
--   and contact window refuse after this file, so when they go out they go first.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. Safe to run twice (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged (grants and owners kept).
-- VERIFY: tests/consent_tie_opt_out/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_consent_tie_opt_out_rollback.sql (exact).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- the one safe reader of a time in consent evidence or customer metadata (ARC-7; the tenant specialist's probe on #728:
-- NN-8, SEC-13, TEN-3). merged_at, merge_of, carried_by_merge, received_at and redirected_from_merged are reserved: only
-- the merge and the consent write guard write them, the guard strips them from any other insert. A value that is not
-- an ISO time with its offset (as jsonb writes a timestamptz) reads as NULL, never an error, so a bad stored value can
-- neither break a write nor a read. Immutable: with its offset given, the result does not depend on the time zone or
-- date style. Server only (every reader is security definer)
do $$ begin
  if to_regprocedure('public.zella_evidence_time(jsonb,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_evidence_time(jsonb,text)'))) <> '4be8b3fa9720cedf95afbadd48ab86ee' then
    raise exception 'VERSION_MISMATCH: zella_evidence_time is not this file''s';
  end if;
end $$;
create or replace function public.zella_evidence_time(p_evidence jsonb, p_key text) returns timestamptz
language plpgsql immutable set search_path = '' as $f$
declare v text;
begin
  if jsonb_typeof(p_evidence) is distinct from 'object' or jsonb_typeof(p_evidence -> p_key) is distinct from 'string' then return null; end if;
  v := p_evidence ->> p_key;
  if v !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]{1,6})?(Z|[+-][0-9]{2}(:?[0-9]{2}(:?[0-9]{2})?)?)$' then return null; end if;
  begin
    return v::timestamptz;
  exception when data_exception then return null;
  end;
end $f$;
revoke all on function public.zella_evidence_time(jsonb, text) from public, anon, authenticated, service_role;
-- the merge time on a consent row is trusted only when the merge ledger confirms it (CodeAnt P2 on #728, ruling: merge
-- provenance comes from the server-only ledger zella_customer_merges, written only by zella_merge_customers): a row's
-- evidence merged_at counts only when the ledger holds a merge in that business of the record named by its merge_of,
-- at exactly that time. Anything else (a value written around the guard, a legacy row, no ledger yet) is NULL: the
-- opt-in then counts as an ordinary row. Never an error. Server only
do $$ begin
  if to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)'))) <> 'f4a0da9805b015bd84fa1830e4cd8f78' then
    raise exception 'VERSION_MISMATCH: zella_merge_marker_time is not this file''s';
  end if;
end $$;
create or replace function public.zella_merge_marker_time(p_business_id uuid, p_evidence jsonb) returns timestamptz
language plpgsql stable set search_path = '' as $f$
declare v_at timestamptz := public.zella_evidence_time(p_evidence, 'merged_at'); v_of uuid;
begin
  if v_at is null or jsonb_typeof(p_evidence -> 'merge_of') is distinct from 'string'
     or (p_evidence ->> 'merge_of') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     or to_regclass('public.zella_customer_merges') is null then
    return null;
  end if;
  v_of := (p_evidence ->> 'merge_of')::uuid;
  if exists (select 1 from public.zella_customer_merges m where m.business_id = p_business_id and m.dropped_id = v_of and m.merged_at = v_at) then
    return v_at;
  end if;
  return null;
end $f$;
revoke all on function public.zella_merge_marker_time(uuid, jsonb) from public, anon, authenticated, service_role;
-- the same for an id (ruling on #728): merged_into and merged_at on customers.metadata are written only by the merge.
-- A value that is not a uuid reads as NULL ("not merged" for that step), never an error. Server only
do $$ begin
  if to_regprocedure('public.zella_evidence_uuid(jsonb,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_evidence_uuid(jsonb,text)'))) <> '89a958a990a398060903a33883097f1d' then
    raise exception 'VERSION_MISMATCH: zella_evidence_uuid is not this file''s';
  end if;
end $$;
create or replace function public.zella_evidence_uuid(p_evidence jsonb, p_key text) returns uuid
language sql immutable set search_path = '' as $f$
  select case when jsonb_typeof(p_evidence -> p_key) = 'string'
               and (p_evidence ->> p_key) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then (p_evidence ->> p_key)::uuid end
$f$;
revoke all on function public.zella_evidence_uuid(jsonb, text) from public, anon, authenticated, service_role;

do $$
declare
  v constant jsonb := jsonb_build_array(
    jsonb_build_object('sig', 'public.zella_can_contact(uuid,uuid,text,text)', 'from', 'db66f83dd854c97d30c5ee08b6b310db', 'to', 'afa07dc5f588757d45e9e7dfccae6f4b',
      'edits', jsonb_build_array(jsonb_build_array($o$  select status into v_latest from public.contact_consents
   where business_id = p_business_id and channel = p_channel and purpose = p_purpose
     and (customer_id = c.id or (v_digits is not null and phone_digits = v_digits) or (v_mail is not null and email_lower = v_mail))
   order by recorded_at desc limit 1;$o$,
        $n$  -- zella_consent_tie_opt_out (D-247): the one effective-consent rule, shared with the customer merge; an opt-out wins a tie
  v_latest := public.zella_consent_latest(p_business_id, c.id, v_digits, v_mail, p_channel, p_purpose);$n$, 1))),
    jsonb_build_object('sig', 'public.zella_unsubscribe_email(text)', 'from', '90e424307e1e33acfe9b83c478531325', 'to', '5a0f48f280928d329ca5434419f06c5d',
      'edits', jsonb_build_array(jsonb_build_array($o$order by c.recorded_at desc limit 1$o$,
        $n$and (c.status = 'opted_out' or (c.recorded_at <= clock_timestamp() and not coalesce(c.recorded_at > public.zella_merge_marker_time(c.business_id, c.evidence), false))) order by c.recorded_at desc, (c.status = 'opted_out') desc limit 1$n$, 2))),
    jsonb_build_object('sig', 'public.zella_admin_contact_lookup(uuid,text,text)', 'from', '35ca7417017d5cc8cd74761ebe7ad328', 'to', '038e18d1c603a35e5b8baa8bf54bfa60',
      'edits', jsonb_build_array(jsonb_build_array($o$           k.channel, k.purpose, k.status, k.source, k.recorded_at,$o$,
        $n$           k.channel, k.purpose, k.status, k.source, k.recorded_at, k.evidence,$n$, 1),
        jsonb_build_array($o$     where (a.ident, a.channel) in (select ident, channel from allcons where hit)
     order by a.ident, a.channel, a.purpose, a.recorded_at desc),$o$,
        $n$     where (a.ident, a.channel) in (select ident, channel from allcons where hit)
       and (a.status = 'opted_out' or (a.recorded_at <= clock_timestamp() and not coalesce(a.recorded_at > public.zella_merge_marker_time(p_business, a.evidence), false)))   -- a future-dated opt-in waits for its time (#728, c); one a merge brought in dated after it never counts (#728, B)
     order by a.ident, a.channel, a.purpose, a.recorded_at desc, (a.status = 'opted_out') desc),   -- an opt-out wins a tie (D-247)$n$, 1))));
  r jsonb; e jsonb; s text; d text; v_new text; n integer;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)'))) <> '5791cc918f23bada18dd2f38f277cd4d' then
    raise exception 'VERSION_MISMATCH: zella_consent_latest is not this file''s';
  end if;
  -- check everything first, change nothing until every function is a version this file knows
  for r in select * from jsonb_array_elements(v) loop
    s := r ->> 'sig';
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    if d = r ->> 'to' then
      if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_consent_tie_opt_out' and a.signature = s
                       and md5(a.definition) = a.definition_md5 and a.definition_md5 = r ->> 'from') then
        raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', s;
      end if;
    elsif d <> r ->> 'from' then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, d;
    end if;
  end loop;
  for r in select * from jsonb_array_elements(v) loop
    s := r ->> 'sig'; d := pg_get_functiondef(s::regprocedure);
    if md5(d) = r ->> 'to' then continue; end if;
    v_new := d;
    for e in select * from jsonb_array_elements(r -> 'edits') loop
      n := (length(v_new) - length(replace(v_new, e ->> 0, ''))) / length(e ->> 0);
      if n <> (e ->> 2)::integer then raise exception 'VERSION_MISMATCH: % does not hold the text this file edits % time(s)', s, e ->> 2; end if;
      v_new := replace(v_new, e ->> 0, e ->> 1);
    end loop;
    if md5(v_new) <> r ->> 'to' then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', s, md5(v_new); end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_consent_tie_opt_out', s, d, md5(d)) on conflict (migration, signature) do nothing;
    execute v_new;
  end loop;
end $$;

-- zella_claim_callbacks reads a caller's latest call consent by number on its own (a caller not in the CRM): the same
-- rule here too (backend review on #728), so it holds in every deploy order, also before the messaging safety order.
-- Exactly the text sql/zella_consent_tie_callbacks.sql writes (it reads service-call consent only, purpose
-- 'transactional', CodeAnt P1 on #728), on production's version or contact window's (each an exact pair; on contact
-- window's the result is that file's own version, which it then accepts as done). Live switches' version alone (contact
-- window not yet applied) is refused, naming the file to apply first; if the callbacks file already made the edit,
-- nothing changes. Live switches and contact window refuse after this file, so they go first when they go out
do $$
declare
  s constant text := 'public.zella_claim_callbacks(integer)';
  pairs constant jsonb := '[["f461b104451734eb97ab673d9dcce9e0", "994dac9122ca3eb7f73106a6595aeadd"], ["a02b3cdd66649320c5037a3447eddec9", "31f7d8005535f2fdec7291af6dd30fe1"]]';
  o constant text := $o$order by k.recorded_at desc limit 1), false);$o$;
  n constant text := $n$and k.purpose = 'transactional' and (k.status = 'opted_out' or (k.recorded_at <= clock_timestamp() and not coalesce(k.recorded_at > public.zella_merge_marker_time(k.business_id, k.evidence), false)))
                                order by k.recorded_at desc, (k.status = 'opted_out') desc limit 1), false);   -- zella_consent_tie_callbacks (D-247; #728, c): an opt-out wins a tie, a future-dated opt-in waits for its time$n$;
  d text; v_new text; v_to text;
begin
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  -- already this rule's: made by this file (its original archived here), or by the callbacks file (archived there)
  if exists (select 1 from jsonb_array_elements(pairs) p where p ->> 1 = md5(d)) then
    if not exists (select 1 from public.zella_function_archive a, jsonb_array_elements(pairs) p
                    where a.signature = s and a.migration in ('zella_consent_tie_opt_out', 'zella_consent_tie_callbacks')
                      and p ->> 1 = md5(d) and md5(a.definition) = a.definition_md5 and a.definition_md5 = p ->> 0) then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', s;
    end if;
    return;
  end if;
  if md5(d) = '0852ba59a692af5bcaf267f21e2655ed' then
    raise exception 'VERSION_MISMATCH: zella_claim_callbacks is live switches'' version: apply sql/zella_contact_window.sql first';
  end if;
  v_to := (select p ->> 1 from jsonb_array_elements(pairs) p where p ->> 0 = md5(d));
  if v_to is null then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, md5(d); end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then
    raise exception 'VERSION_MISMATCH: % does not hold the text this file edits exactly once', s;
  end if;
  v_new := replace(d, o, n);
  if md5(v_new) <> v_to then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', s, md5(v_new); end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_consent_tie_opt_out', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute v_new;
end $$;

-- the one effective-consent rule (ARC-7): a customer's latest consent for a channel and purpose, from its own rows and
-- the rows of its number and address (as zella_can_contact has always read it), an opt-out first at the same moment.
-- An opt-in dated in the future (a bad import or clock) does not count until its time; an opt-out counts whatever its
-- date (owner ruling on #728, option c; NN-8: it only ever makes contact less likely). An opt-in a customer merge
-- brought in, dated after that merge (its evidence's merged_at), never counts: a future-dated opt-in can't undo the
-- merge's opt-out once its time comes, while a consent recorded after the merge counts as usual (option B). The clock is the moment of
-- reading, so an opt-in written earlier in the same transaction counts. zella_can_contact and zella_merge_customers
-- both use it, so they can't drift apart. Server only
create or replace function public.zella_consent_latest(p_business_id uuid, p_customer_id uuid, p_digits text, p_email text, p_channel text, p_purpose text)
returns text
language sql volatile security definer set search_path = '' as $f$
  select k.status from public.contact_consents k
   where k.business_id = p_business_id and k.channel = p_channel and k.purpose = p_purpose
     and (k.customer_id = p_customer_id or (p_digits is not null and k.phone_digits = p_digits) or (p_email is not null and k.email_lower = p_email))
     and (k.status = 'opted_out' or (k.recorded_at <= clock_timestamp() and not coalesce(k.recorded_at > public.zella_merge_marker_time(k.business_id, k.evidence), false)))
   order by k.recorded_at desc, (k.status = 'opted_out') desc limit 1
$f$;
revoke all on function public.zella_consent_latest(uuid, uuid, text, text, text, text) from public, anon, authenticated, service_role;
commit;
