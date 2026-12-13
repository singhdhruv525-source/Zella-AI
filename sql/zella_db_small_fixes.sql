-- Small database fixes from the backend check (13 Dec 2026; docs/BACKEND_CHECK_2026-12-13.pdf items 11, 12, 24, 25,
-- 26 and 27). Safe to run twice; refuses unexpected definitions. Rollback: sql/rollback/zella_db_small_fixes_rollback.sql
-- (exact: everything changed is recorded first in public.zella_db_small_fixes_record). No data changes.
-- Verify: tests/db_small_fixes/run.sh on an ISOLATED copy of production (tests/lib/build_live.sh). Never production.
--   11. calls_view gets security_barrier, like sms_message_log and email_message_log: a function in a caller's WHERE
--       clause can't see rows before the view's own membership filter has run (SEC-10).
--   12. zella_module_on answers only the server, members of that business and platform admins; anyone else gets false
--       (before, any signed-in user could ask whether another business had a module on, NN-1 / TEN-3).
--   24. Every foreign key without an index that starts with its columns gets one (DB-15), including the same-business
--       keys of sql/zella_same_business_links.sql when that file ran first.
--   25. Six read policies compared user_id with auth.uid() on every row; they now call (select auth.uid()) once per
--       query (Supabase's RLS performance advice). Same meaning.
--   26. zella_business_deletion_freeze_note gets a fixed search_path (SEC-5).
--   27. 23 small helper functions that read no data were executable by anyone (PUBLIC). The 15 with their own grants
--       are now executable by signed-in users and the server only (SEC-6); no screen calls them before sign-in. The 8
--       still on Postgres's built-in default (no ACL) are left as they are: no command can restore that default, so
--       their rollback could not be exact. They wait for the platform-wide default-grant decision (D-203).
-- Item 13 (staff can read appointment_confirmation_codes.code_hash) needs no change: staff screens already read the
-- code itself (BookingPanel), so hiding its hash protects nothing.
-- WHO CAN DO WHAT AFTER: as before, except anonymous callers can't call the 23 helpers, and only members, platform
-- admins and the server get a real answer from zella_module_on.
-- VERSION GUARD (DB-3): zella_module_on must be production's body (792a65ff55de001a61814e5c47bc5b80, live 13 Dec 2026)
-- or this file's; each policy must be production's text or this file's; the helpers must exist.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

create table if not exists public.zella_db_small_fixes_record (
  kind text not null, name text not null, detail jsonb, primary key (kind, name)
);
alter table public.zella_db_small_fixes_record enable row level security;
revoke all on public.zella_db_small_fixes_record from public, anon, authenticated;
comment on table public.zella_db_small_fixes_record is 'What sql/zella_db_small_fixes.sql changed, for its exact rollback.';

-- 11. calls_view
do $$ begin
  if not coalesce((select 'security_barrier=true' = any(reloptions) from pg_class where oid = 'public.calls_view'::regclass), false) then
    insert into public.zella_db_small_fixes_record values ('view_barrier', 'calls_view', null) on conflict do nothing;
    alter view public.calls_view set (security_barrier = true);
  end if;
end $$;

-- 12. zella_module_on
do $$
declare
  fn regprocedure := 'public.zella_module_on(uuid,text)'::regprocedure;
  src_old text := 'where bm.business_id = p_business_id
       and bm.enabled';
  src_new text := 'where bm.business_id = p_business_id
       -- only the server, the business''s own members and platform admins get a real answer (NN-1)
       and (auth.uid() is null or public.is_business_member(p_business_id) or public.is_platform_admin())
       and bm.enabled';
  v text; d text;
begin
  select prosrc into v from pg_proc where oid = fn;
  if position('public.is_business_member(p_business_id)' in v) > 0 then return; end if;
  if md5(v) <> '792a65ff55de001a61814e5c47bc5b80' or position(src_old in v) = 0 then raise exception 'VERSION_MISMATCH: %', fn; end if;
  d := pg_get_functiondef(fn);
  insert into public.zella_db_small_fixes_record values ('function', fn::text, jsonb_build_object('def', d)) on conflict do nothing;
  execute replace(d, src_old, src_new);
end $$;

-- 26. search_path
do $$ begin
  if not exists (select 1 from pg_proc where oid = 'public.zella_business_deletion_freeze_note()'::regprocedure and proconfig is not null) then
    insert into public.zella_db_small_fixes_record values ('search_path', 'public.zella_business_deletion_freeze_note()', null) on conflict do nothing;
    alter function public.zella_business_deletion_freeze_note() set search_path = public;
  end if;
end $$;

-- 27. helpers: signed-in users and the server only
do $$
declare f text; p regprocedure;
begin
  foreach f in array array['zella_appointment_holds_time', 'zella_b3_like', 'zella_brain_tool_defs', 'zella_capability_catalog',
    'zella_channel_supported', 'zella_currency_exponent', 'zella_digits', 'zella_escalation_trigger_keys', 'zella_language_catalog',
    'zella_minor_to_amount', 'zella_offer_channel_requires', 'zella_offer_reason_text', 'zella_offer_rule_requires',
    'zella_offer_rule_results', 'zella_offer_summary', 'zella_offer_terms', 'zella_offer_type_requires', 'zella_record_due',
    'zella_slot_say', 'zella_stripe_event_types', 'zella_subscription_transition_ok', 'zella_usd_text', 'zella_valid_email'] loop
    for p in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname = f loop
      if not has_function_privilege('anon', p, 'execute') then continue; end if;   -- already done
      -- a function still on Postgres's built-in default (no ACL of its own) is left alone: once changed, no command
      -- can give it that default back, so the rollback could not be exact (QA-5); those wait for D-203
      if (select proacl from pg_proc where oid = p) is null then continue; end if;
      -- the rollback grants again as the owner: a grant made by someone else can't be restored exactly, so it is left alone
      if exists (select 1 from pg_proc, aclexplode(proacl) e where oid = p and e.grantor <> proowner) then continue; end if;
      insert into public.zella_db_small_fixes_record
      values ('acl', p::text, jsonb_build_object('acl', (select proacl::text from pg_proc where oid = p))) on conflict do nothing;
      execute format('revoke execute on function %s from public, anon', p);
      execute format('grant execute on function %s to authenticated, service_role', p);
    end loop;
  end loop;
  if not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_valid_email') then
    raise exception 'VERSION_MISMATCH: helper functions missing';
  end if;
end $$;

-- 25. read policies: auth.uid() once per query
do $$
declare r record; q text; want text;
begin
  -- all six must be there: a missing one is an unexpected schema, refused before anything changes
  if (select count(*) from pg_policies where schemaname = 'public' and (tablename, policyname) in (
        ('legal_acceptances', 'legal_acceptances_read'), ('ownership_transfers', 'ownership_transfers_people_read'),
        ('location_settings', 'location_settings_manager_read'), ('member_locations', 'member_locations_read'),
        ('support_access_grants', 'support_access_grants_owner_read'), ('billing_payment_consents', 'billing_payment_consents_owner_read'))) <> 6 then
    raise exception 'VERSION_MISMATCH: one of the six read policies is missing';
  end if;
  for r in select * from pg_policies where schemaname = 'public' and (tablename, policyname) in (
             ('legal_acceptances', 'legal_acceptances_read'), ('ownership_transfers', 'ownership_transfers_people_read'),
             ('location_settings', 'location_settings_manager_read'), ('member_locations', 'member_locations_read'),
             ('support_access_grants', 'support_access_grants_owner_read'), ('billing_payment_consents', 'billing_payment_consents_owner_read')) loop
    if position('( SELECT auth.uid()' in r.qual) > 0 then continue; end if;   -- already done
    if r.cmd <> 'SELECT' or r.with_check is not null or (length(r.qual) - length(replace(r.qual, 'auth.uid()', ''))) / 10 <> 1 then
      raise exception 'VERSION_MISMATCH: policy % on %', r.policyname, r.tablename;
    end if;
    want := replace(r.qual, 'auth.uid()', '(select auth.uid())');
    insert into public.zella_db_small_fixes_record values ('policy', r.tablename || '.' || r.policyname, jsonb_build_object('qual', r.qual))
      on conflict do nothing;
    execute format('alter policy %I on public.%I using (%s)', r.policyname, r.tablename, want);
  end loop;
end $$;

-- 24. an index for every foreign key that has none starting with its columns
do $$
declare r record; idx text;
begin
  for r in
    select c.conname, cl.relname tbl, c.conkey,
           (select string_agg(quote_ident(a.attname), ', ' order by k.ord) from unnest(c.conkey) with ordinality k(attnum, ord)
              join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.attnum) cols
      from pg_constraint c join pg_class cl on cl.oid = c.conrelid
     where c.contype = 'f' and cl.relnamespace = 'public'::regnamespace and cl.relkind in ('r', 'p') and c.conparentid = 0
       and not exists (select 1 from pg_index x where x.indrelid = c.conrelid and x.indpred is null and x.indisvalid and x.indisready
                        and (x.indkey::int2[])[0:array_length(c.conkey, 1) - 1] @> c.conkey
                        and (x.indkey::int2[])[0:array_length(c.conkey, 1) - 1] <@ c.conkey)
  loop
    idx := left(r.tbl, 30) || '_' || left(replace(replace(r.cols, '"', ''), ', ', '_'), 26) || '_fkx';
    if to_regclass('public.' || idx) is not null then idx := left(idx, 55) || '_' || substr(md5(r.conname), 1, 4); end if;
    execute format('create index %I on public.%I (%s)', idx, r.tbl, r.cols);
    insert into public.zella_db_small_fixes_record values ('index', idx, jsonb_build_object('table', r.tbl, 'for', r.conname));
  end loop;
end $$;
commit;
