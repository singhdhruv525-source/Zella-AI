-- Cases for sql/zella_tenant_mismatch_log.sql (tenant isolation audit F-13). Isolated Postgres only; fake data (SEC-4).
-- Business A (trusted, bound) and Business B (owns the foreign record). Each case raises on failure and prints PASS.
\set ON_ERROR_STOP on
-- the red run (without the file) stops part way: start from a clean slate
drop function if exists public.zt6_entry(); drop function if exists public.zt6_member_entry(); drop function if exists public.zt6_anon_entry();
drop function if exists public.zt6_lost(); drop function if exists public.zt6_adapter_path();
drop function if exists public.zt6_keys(); drop function if exists public.zt6_values();
delete from public.customers where business_id in ('6a000000-0000-4000-8000-00000000000a', '6a000000-0000-4000-8000-00000000000b');
delete from public.businesses where id in ('6a000000-0000-4000-8000-00000000000a', '6a000000-0000-4000-8000-00000000000b');
insert into public.businesses (id, name) values
  ('6a000000-0000-4000-8000-00000000000a', 'zt6 Business A'), ('6a000000-0000-4000-8000-00000000000b', 'zt6 Business B');
insert into public.customers (id, business_id, first_name, phone) values
  ('6a000000-0000-4000-8000-0000000000cb', '6a000000-0000-4000-8000-00000000000b', 'Bea', '+15555550102');

-- Stand-ins for callers: the log keeps a function name only when it names a real database function.
create function public.zt6_lost() returns void language sql as 'select';
create function public.zt6_adapter_path() returns void language sql as 'select';
create function public.zt6_keys() returns void language sql as 'select';
create function public.zt6_values() returns void language sql as 'select';

-- An entry function in the shape every caller uses (path a): the guarded work runs in a subtransaction; a
-- TENANT_MISMATCH refusal rolls that work back, is recorded, and the function answers with a code.
create function public.zt6_entry() returns text language plpgsql security definer set search_path = public as $$
declare v_ctx jsonb; v_msg text; v_state text;
begin
  begin
    insert into public.customers (business_id, first_name, phone) values ('6a000000-0000-4000-8000-00000000000b', 'zt6 refused write', '+15555550103');
    v_ctx := jsonb_build_object('function', 'zt6_entry', 'reason', 'customer_other_business',
      'actor_kind', 'worker', 'business_id', '6a000000-0000-4000-8000-00000000000A', 'other_business_id', '6a000000-0000-4000-8000-00000000000b',
      'ids', jsonb_build_object('customer_id', '6a000000-0000-4000-8000-0000000000cb', 'phone', '+15555550102', 'digits', '5555550102',
                                'email', 'ann@example.com', 'provider_message_id', '6a000000-0000-4000-8000-00000000a1ad', 'note', 'two words', 'count', 7,
                                'dashed', '555-555-0102', 'dotted', '555.555.0102'));
    perform public.zella_refuse_tenant_mismatch(v_ctx);
    return 'not refused';
  exception when others then
    get stacked diagnostics v_msg = message_text, v_state = returned_sqlstate;
    if v_msg not like 'TENANT_MISMATCH%' then raise; end if;
    if v_state <> '23514' or v_msg <> 'TENANT_MISMATCH: customer_other_business' then raise exception 'wrong refusal: % %', v_state, v_msg; end if;
    perform public.zella_record_tenant_mismatch(v_ctx);   -- the context it gave, never the error's detail
    return 'refused';
  end;
end $$;
revoke all on function public.zt6_entry() from public;
grant execute on function public.zt6_entry() to service_role;

set role service_role;
do $$ begin if public.zt6_entry() <> 'refused' then raise exception 'FAIL entry did not refuse'; end if; end $$;
reset role;
do $$ declare m public.tenant_mismatches; begin
  if exists (select 1 from public.customers where first_name = 'zt6 refused write') then raise exception 'FAIL the refused write was kept'; end if;
  select * into strict m from public.tenant_mismatches;
  if m.scope <> 'business' or m.trusted_business_id <> '6a000000-0000-4000-8000-00000000000a' or m.other_business_id <> '6a000000-0000-4000-8000-00000000000b'
     or m.actor_kind <> 'worker' or m.function_name <> 'zt6_entry' or m.reason <> 'customer_other_business' then
    raise exception 'FAIL wrong record: %', row_to_json(m);
  end if;
  -- known ID keys keep their name; any other key is stored as other_<n> (in key order), its value sanitized the same way
  if m.ids <> '{"customer_id": "6a000000-0000-4000-8000-0000000000cb", "provider_message_id": "6a000000-0000-4000-8000-00000000a1ad", "other_1": "redacted",
                "other_2": "redacted", "other_3": "redacted", "other_4": "redacted", "other_5": "redacted", "other_6": "redacted",
                "other_7": "redacted"}'::jsonb then
    raise exception 'FAIL ids not sanitized: %', m.ids;
  end if;
  if m.alert_id is null or not exists (select 1 from public.platform_alerts a where a.id = m.alert_id and a.kind = 'tenant_mismatch'
       and a.severity = 'urgent' and a.business_id is null and a.dedupe_key = 'tenant_mismatch' and a.status = 'open'
       and a.detail = 'zt6_entry: customer_other_business' and a.meta ->> 'last_id' = m.id::text) then
    raise exception 'FAIL no grouped urgent alert for the record';
  end if;
end $$;
select 'PASS path a: the refused write rolled back, the refusal is recorded under A with B named, IDs only (phone in any format, digits, email, free text redacted), one urgent alert';

-- Path b: a refusal that escapes to the adapter rolls back everything, the record included; the adapter then posts the
-- error's details in a new request.
\set ON_ERROR_STOP off
begin;
set local role service_role;
select public.zella_record_tenant_mismatch('{"function": "zt6_lost", "reason": "lost_with_the_refusal"}');
select public.zella_refuse_tenant_mismatch('{"function": "zt6_adapter_path", "reason": "call_other_business", "actor_kind": "webhook",
  "business_id": "6a000000-0000-4000-8000-00000000000a", "ids": {"provider_call_id": "6a000000-0000-4000-8000-0000000c0b1b"}}');
commit;
\set ON_ERROR_STOP on
do $$ begin
  if exists (select 1 from public.tenant_mismatches where function_name = 'zt6_lost') then raise exception 'FAIL a record inside the refused transaction survived'; end if;
end $$;
set role service_role;
select public.zella_record_tenant_mismatch(public.zella_tenant_mismatch_clean('{"function": "zt6_adapter_path", "reason": "call_other_business",
  "actor_kind": "webhook", "business_id": "6a000000-0000-4000-8000-00000000000a", "ids": {"provider_call_id": "6a000000-0000-4000-8000-0000000c0b1b"}}')) is not null as recorded \gset
reset role;
do $$ begin
  if (select count(*) from public.tenant_mismatches where function_name = 'zt6_adapter_path' and actor_kind = 'webhook'
        and ids = '{"provider_call_id": "6a000000-0000-4000-8000-0000000c0b1b"}') <> 1 then raise exception 'FAIL the adapter''s record is missing'; end if;
  if (select count(*) from public.platform_alerts where kind = 'tenant_mismatch' and status = 'open') <> 1
     or (select occurrences from public.platform_alerts where kind = 'tenant_mismatch' and status = 'open') <> 2 then
    raise exception 'FAIL not one grouped alert with 2 occurrences';
  end if;
end $$;
select 'PASS path b: the escaped refusal kept nothing, the adapter''s new request recorded it; one open alert, occurrences 2';

-- Junk input never fails the record and never stores free text; an alert rule switched off can't silence it (urgent).
insert into public.platform_alert_rules (kind, enabled) values ('tenant_mismatch', false);
set role service_role;
select public.zella_record_tenant_mismatch('[1, "ann@example.com"]'::jsonb) is not null as r1 \gset
select public.zella_record_tenant_mismatch('{"function": "Drop Table x;", "reason": "+15555550102", "actor_kind": "root", "business_id": "not-a-uuid", "ids": ["a"]}') is not null as r2 \gset
reset role;
do $$ begin
  if (select count(*) from public.tenant_mismatches where function_name = 'unknown' and reason = 'unspecified' and actor_kind = 'service'
        and scope = 'platform' and trusted_business_id is null and ids = '{}') <> 2 then raise exception 'FAIL junk input not normalized'; end if;
  if (select occurrences from public.platform_alerts where kind = 'tenant_mismatch' and status = 'open') <> 4 then
    raise exception 'FAIL a switched off rule silenced the urgent alert';
  end if;
end $$;
select 'PASS junk input is stored as unknown, unspecified, service, platform with no IDs; a switched off rule does not silence the alert';

-- Personal data in a key name never reaches the log: only known ID keys keep their name (PRV-7).
set role service_role;
select public.zella_record_tenant_mismatch('{"function": "zt6_keys", "reason": "call_other_business",
  "ids": {"email_ann_example_com": "evt_k1", "john_smith": "evt_k2", "call_id": "6a000000-0000-4000-8000-0000000001cb"}}') is not null as r3 \gset
-- a name under a known ID key is redacted too, with or without a number on the end: only a UUID is kept (the provider
-- IDs the callers pass, Telnyx and Vapi, are UUIDs)
select public.zella_record_tenant_mismatch('{"function": "zt6_values", "reason": "call_other_business",
  "ids": {"customer_id": "Alice", "lead_id": "john_smith", "call_id": "ANN-LEE", "event_id": "Alice-1", "provider_call_id": "john_smith.42",
          "provider_event_id": "ANN-LEE-7", "provider_message_id": "evt_3fa9", "message_id": "6A000000-0000-4000-8000-0000000A1A1B"}}') is not null as r4 \gset
reset role;
do $$ declare m public.tenant_mismatches; begin
  select * into strict m from public.tenant_mismatches where function_name = 'zt6_keys';
  if m.ids::text ~* 'ann|example|john|smith' then raise exception 'FAIL personal data in a key reached the log: %', m.ids; end if;
  if m.ids <> '{"call_id": "6a000000-0000-4000-8000-0000000001cb", "other_1": "redacted", "other_2": "redacted"}'::jsonb then
    raise exception 'FAIL unknown keys not renamed: %', m.ids;
  end if;
  select * into strict m from public.tenant_mismatches where function_name = 'zt6_values';
  if m.ids <> '{"customer_id": "redacted", "lead_id": "redacted", "call_id": "redacted", "event_id": "redacted", "provider_call_id": "redacted",
                "provider_event_id": "redacted", "provider_message_id": "redacted", "message_id": "6a000000-0000-4000-8000-0000000a1a1b"}'::jsonb then
    raise exception 'FAIL a name under a known key was kept: %', m.ids;
  end if;
end $$;
select 'PASS a key that is not a known ID name is stored as other_<n>, so personal data in a key never reaches the log; a name under a known key (Alice, john_smith, Alice-1, john_smith.42, ANN-LEE-7) is redacted; a UUID is kept';

-- The function and the reason are codes, never free text: a function is kept only when it names a real database
-- function (an n8n or edge adapter names the database function it called), a reason only when it is a known code;
-- anything else (alice, n8n_john_smith, edge_alice) is unknown, and a reason that is not a code is unspecified, in the
-- row and in the alert.
set role service_role;
select public.zella_record_tenant_mismatch('{"function": "alice", "reason": "john_smith", "business_id": "6a000000-0000-4000-8000-00000000000a"}') is not null as r5 \gset
select public.zella_record_tenant_mismatch('{"function": "zella_record_tenant_mismatch", "reason": "call_id"}') is not null as r6 \gset
select public.zella_record_tenant_mismatch('{"function": "zella_tenant_mismatch_clean", "reason": "resource_ids"}') is not null as r7 \gset
select public.zella_record_tenant_mismatch('{"function": "n8n_john_smith", "reason": "call_id"}') is not null as r8 \gset
select public.zella_record_tenant_mismatch('{"function": "edge_alice", "reason": "call_id"}') is not null as r9 \gset
reset role;
do $$ begin
  if exists (select 1 from public.tenant_mismatches where function_name ~ 'alice|john|smith' or reason ~ 'john|smith')
     or exists (select 1 from public.platform_alerts where kind = 'tenant_mismatch' and (detail ~* 'alice|john|smith' or meta::text ~* 'alice|john|smith')) then
    raise exception 'FAIL a name in function or reason reached the log or the alert';
  end if;
  if not exists (select 1 from public.tenant_mismatches where function_name = 'unknown' and reason = 'unspecified' and trusted_business_id = '6a000000-0000-4000-8000-00000000000a')
     or not exists (select 1 from public.tenant_mismatches where function_name = 'zella_record_tenant_mismatch' and reason = 'call_id')
     or not exists (select 1 from public.tenant_mismatches where function_name = 'zella_tenant_mismatch_clean' and reason = 'resource_ids')
     or (select count(*) from public.tenant_mismatches where function_name = 'unknown' and reason = 'call_id') <> 2 then
    raise exception 'FAIL known functions and reason codes were not kept';
  end if;
end $$;
select 'PASS a name given as the function or the reason is stored as unknown and unspecified; real function names and known reason codes are kept; adapter-shaped names (n8n_john_smith, edge_alice) are unknown';

-- Who may do what (SEC-6, SEC-7).
do $$ begin
  if has_function_privilege('anon', 'public.zella_record_tenant_mismatch(jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.zella_record_tenant_mismatch(jsonb)', 'execute')
     or has_function_privilege('anon', 'public.zella_tenant_mismatch_clean(jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.zella_tenant_mismatch_clean(jsonb)', 'execute')
     or has_function_privilege('anon', 'public.zella_refuse_tenant_mismatch(jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.zella_refuse_tenant_mismatch(jsonb)', 'execute')
     or not has_function_privilege('service_role', 'public.zella_refuse_tenant_mismatch(jsonb)', 'execute')
     or not has_function_privilege('service_role', 'public.zella_record_tenant_mismatch(jsonb)', 'execute')
     or has_table_privilege('anon', 'public.tenant_mismatches', 'select') or has_table_privilege('authenticated', 'public.tenant_mismatches', 'select')
     or not has_table_privilege('service_role', 'public.tenant_mismatches', 'select')
     or has_table_privilege('service_role', 'public.tenant_mismatches', 'insert,update,delete,truncate') then
    raise exception 'FAIL grants';
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.tenant_mismatches'::regclass)
     or not exists (select 1 from pg_policies where tablename = 'tenant_mismatches' and policyname = 'zella_mfa_required' and permissive = 'RESTRICTIVE')
     or (select count(*) from pg_policies where tablename = 'tenant_mismatches') <> 1 then
    raise exception 'FAIL row security';
  end if;
end $$;
select 'PASS only the service role runs the functions and reads; anon and signed in people can do neither; row security on with no open policy';

-- Append only: never changed; deleted only after 7 years (PRV-4).
do $$ declare ok boolean; begin
  begin update public.tenant_mismatches set reason = 'changed'; ok := true; exception when others then ok := sqlerrm not like 'APPEND_ONLY%'; end;
  if ok then raise exception 'FAIL an update was allowed'; end if;
  begin delete from public.tenant_mismatches; ok := true; exception when others then ok := sqlerrm not like 'APPEND_ONLY%'; end;
  if ok then raise exception 'FAIL a delete was allowed'; end if;
  insert into public.tenant_mismatches (occurred_at, scope, actor_kind, function_name, reason) values (now() - interval '7 years 1 day', 'platform', 'service', 'zt6_old', 'old');
  delete from public.tenant_mismatches where function_name = 'zt6_old';
  if exists (select 1 from public.tenant_mismatches where function_name = 'zt6_old') then raise exception 'FAIL an expired row could not be deleted'; end if;
end $$;
select 'PASS rows are never updated or deleted, except deletion after their 7 year retention';
-- A business export never carries the log (TEN-8): it names other businesses and their record IDs.
do $$ begin
  if 'tenant_mismatches' = any (public.zella_export_tables()) then raise exception 'FAIL tenant_mismatches is in a business export'; end if;
  if exists (select 1 from unnest(public.zella_export_tables()) t join information_schema.columns c
               on c.table_schema = 'public' and c.table_name = t and c.column_name = 'other_business_id') then
    raise exception 'FAIL a business export includes a table naming other businesses';
  end if;
end $$;
select 'PASS a business export never includes the log or any table with an other_business_id column';
-- A signed in member's entry point (path a, security definer): the member never sees the other business or its record
-- IDs in the error, and the record still holds them, because the entry point records the context it gave to the
-- refusal, never the error's detail (which is redacted for a signed in person, SEC-14).
create function public.zt6_member_entry() returns text language plpgsql security definer set search_path = public as $$
declare v_ctx jsonb; v_msg text; v_det text;
begin
  v_ctx := jsonb_build_object('function', 'zt6_member_entry', 'reason', 'customer_other_business', 'actor_kind', 'member',
    'business_id', '6a000000-0000-4000-8000-00000000000a', 'other_business_id', '6a000000-0000-4000-8000-00000000000b',
    'ids', jsonb_build_object('customer_id', '6a000000-0000-4000-8000-0000000000cb'));
  begin
    perform public.zella_refuse_tenant_mismatch(v_ctx);
    return 'not refused';
  exception when others then
    get stacked diagnostics v_msg = message_text, v_det = pg_exception_detail;
    if v_msg not like 'TENANT_MISMATCH%' then raise; end if;
    perform public.zella_record_tenant_mismatch(v_ctx);
    return v_msg || ' | ' || coalesce(v_det, '');   -- everything the member could be shown
  end;
end $$;
revoke all on function public.zt6_member_entry() from public;
grant execute on function public.zt6_member_entry() to authenticated;
set role authenticated;
select set_config('request.jwt.claims', '{"sub": "6a000000-0000-4000-8000-0000000000f1", "role": "authenticated", "aal": "aal2"}', false) is not null as c1 \gset
select public.zt6_member_entry() as member_sees \gset
reset role;
select set_config('request.jwt.claims', '', false) is not null as c2 \gset
select set_config('zt6.member_sees', :'member_sees', false) is not null as c3 \gset
do $$ declare m public.tenant_mismatches; v text := current_setting('zt6.member_sees'); begin
  if v not like 'TENANT_MISMATCH: customer_other_business%' or v ~* '00000000000b|0000000000cb' then
    raise exception 'FAIL the member''s error names the other business or its record: %', v;
  end if;
  select * into strict m from public.tenant_mismatches where function_name = 'zt6_member_entry';
  if m.other_business_id is distinct from '6a000000-0000-4000-8000-00000000000b' or m.actor_kind <> 'member'
     or m.ids <> '{"customer_id": "6a000000-0000-4000-8000-0000000000cb"}'::jsonb then
    raise exception 'FAIL the record lost the other business or the IDs: %', row_to_json(m);
  end if;
end $$;
select 'PASS a signed in member''s entry point records the full context (B and the record ID) while the member''s error holds neither';

-- Fail closed (SEC-14): only a trusted server context (the service role, or a direct database session with no request
-- at all) sees the full detail. An anonymous request reaching a guard (role anon, JWT role anon, no user) gets the
-- redacted detail, and the entry point's own record still holds the full context.
create function public.zt6_anon_entry() returns text language plpgsql security definer set search_path = public as $$
declare v_ctx jsonb; v_msg text; v_det text;
begin
  v_ctx := jsonb_build_object('function', 'zt6_anon_entry', 'reason', 'customer_other_business', 'actor_kind', 'link',
    'business_id', '6a000000-0000-4000-8000-00000000000a', 'other_business_id', '6a000000-0000-4000-8000-00000000000b',
    'ids', jsonb_build_object('customer_id', '6a000000-0000-4000-8000-0000000000cb'));
  begin
    perform public.zella_refuse_tenant_mismatch(v_ctx);
    return 'not refused';
  exception when others then
    get stacked diagnostics v_msg = message_text, v_det = pg_exception_detail;
    if v_msg not like 'TENANT_MISMATCH%' then raise; end if;
    perform public.zella_record_tenant_mismatch(v_ctx);
    return v_msg || ' | ' || coalesce(v_det, '');
  end;
end $$;
revoke all on function public.zt6_anon_entry() from public;
grant execute on function public.zt6_anon_entry() to anon;
set role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', false) is not null as c4 \gset
select public.zt6_anon_entry() as anon_sees \gset
reset role;
select set_config('request.jwt.claims', '', false) is not null as c5 \gset
select set_config('zt6.anon_sees', :'anon_sees', false) is not null as c6 \gset
do $$ declare m public.tenant_mismatches; v text := current_setting('zt6.anon_sees'); begin
  if v not like 'TENANT_MISMATCH: customer_other_business%' or v ~* '00000000000b|0000000000cb' then
    raise exception 'FAIL an anonymous caller''s error names the other business or its record: %', v;
  end if;
  select * into strict m from public.tenant_mismatches where function_name = 'zt6_anon_entry';
  if m.other_business_id is distinct from '6a000000-0000-4000-8000-00000000000b'
     or m.ids <> '{"customer_id": "6a000000-0000-4000-8000-0000000000cb"}'::jsonb then
    raise exception 'FAIL the record lost the other business or the IDs: %', row_to_json(m);
  end if;
end $$;
-- the trusted contexts still get the full detail: the service role (role or JWT role) and a direct session
do $$ declare v_det text; begin
  begin perform public.zella_refuse_tenant_mismatch('{"function": "zt6_anon_entry", "reason": "customer_other_business",
      "other_business_id": "6a000000-0000-4000-8000-00000000000b"}');
  exception when others then get stacked diagnostics v_det = pg_exception_detail; end;
  if v_det not like '%00000000000b%' then raise exception 'FAIL a direct database session lost the detail: %', v_det; end if;
end $$;
set role service_role;
select set_config('request.jwt.claims', '{"role": "service_role"}', false) is not null as c7 \gset
do $$ declare v_det text; begin
  begin perform public.zella_refuse_tenant_mismatch('{"function": "zt6_anon_entry", "reason": "customer_other_business",
      "other_business_id": "6a000000-0000-4000-8000-00000000000b"}');
  exception when others then get stacked diagnostics v_det = pg_exception_detail; end;
  if v_det not like '%00000000000b%' then raise exception 'FAIL the service role lost the detail: %', v_det; end if;
end $$;
reset role;
select set_config('request.jwt.claims', '', false) is not null as c8 \gset
select 'PASS fail closed: an anonymous caller''s error holds neither B nor the record (its entry point records both); the service role and a direct session keep the full detail';
drop function public.zt6_entry(); drop function public.zt6_member_entry(); drop function public.zt6_anon_entry(); drop function public.zt6_lost(); drop function public.zt6_adapter_path();
drop function public.zt6_keys(); drop function public.zt6_values();
