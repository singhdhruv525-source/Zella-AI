-- Zella Voice: undoes sql/zella_erase_customer_lost_reason.sql (D-135) exactly. zella_erase_customer goes back to the
-- PR #680 version that file patched and zella_set_lead_stage to production's version (no CUSTOMER_ERASED check), each
-- with its owner and grants (CREATE OR REPLACE keeps both); no row changes, and
-- customers erased in between keep lost_reason cleared. Refuses (ROLLBACK_DRIFT) if either function changed since; safe
-- to run twice (a restored version is left as it is). Runs at read committed only and takes the schema change lock
-- first. Run it before sql/rollback/zella_erase_customer_qualification_rollback.sql, with the owner's approval
-- (NN-4, NN-10). Rules: DB-4, NN-10.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer(uuid,uuid)');
  old_text constant text := $o$qualification = '{}'::jsonb, lost_reason = null, do_not_contact = true$o$;
  new_text constant text := $n$qualification = '{}'::jsonb, do_not_contact = true$n$;
  -- this file's version -> the version before it
  known constant jsonb := jsonb_build_object(
    '10a0c8c72a742121f30d39cdeede5c35', 'ba909e6c5fb325f92c7e943739f322c8',
    '2970037ddd43de9697b76db73e8f5d44', '358e371d1c5114fc5d0817ef43749387',
    '580c04d202388b9e9f4e1b01f8e0730c', '5bdfe8bea4e0ab27d041e022aa145540',
    '6448460379d947aa784efe481b965caa', '3d9807c5e2bfdf797159b1d2a67ec0e9');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  d := pg_get_functiondef(f);
  v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already rolled back
  if not known ? v then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_erase_customer(uuid,uuid) definition';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected restored zella_erase_customer definition'; end if;
  execute d;
end $$;

-- zella_set_lead_stage back to production's version (without the CUSTOMER_ERASED check)
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_set_lead_stage(uuid,text,text,integer)');
  old_text constant text := $o$  if not found or not public.zella_can_edit(c.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if exists (select 1 from public.audit_logs a where a.entity_type = 'customer' and a.entity_id = c.id
              and a.business_id = c.business_id and a.action = 'customer_erased') then raise exception 'CUSTOMER_ERASED'; end if;
$o$;
  new_text constant text := $n$  if not found or not public.zella_can_edit(c.business_id) then raise exception 'NOT_ALLOWED'; end if;
$n$;
  known constant jsonb := jsonb_build_object('3b2a5c1d9ea7a8e884f8d372cbd12e02', '365820b3f2d0b356b19a40e28a9db238');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_set_lead_stage(uuid,text,text,integer) is missing'; end if;
  d := pg_get_functiondef(f);
  v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already rolled back
  if not known ? v then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_set_lead_stage(uuid,text,text,integer) definition';
  end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected restored zella_set_lead_stage definition'; end if;
  execute d;
end $$;
commit;
