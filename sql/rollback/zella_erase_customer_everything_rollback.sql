-- Zella Voice: undoes sql/zella_erase_customer_everything.sql (D-139) exactly. zella_erase_customer goes back to the
-- PR #684 version that file patched and zella_fulfil_data_rights_request to production's version, with their owners
-- and grants (CREATE OR REPLACE keeps both), and zella_erase_customer_records is dropped. No row changes; customers
-- erased in between stay erased. Refuses (ROLLBACK_DRIFT) if any of them changed since; safe to run twice. Runs at read committed only and takes the
-- schema change lock first. Run it before sql/rollback/zella_erase_customer_lost_reason_rollback.sql, with the owner's
-- approval (NN-4, NN-10). Rules: DB-4, NN-10.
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
  h constant regprocedure := to_regprocedure('public.zella_erase_customer_records(uuid,uuid)');
  old_text constant text := $o$  -- zella_erase_customer_everything (D-139): everything else about the customer, in every table
  perform public.zella_erase_customer_records(p_business_id, p_customer_id);
  update public.customers set first_name = 'Deleted',$o$;
  new_text constant text := $n$  update public.customers set first_name = 'Deleted',$n$;
  -- this file's version -> the version before it
  known constant jsonb := jsonb_build_object(
    '4c2171c8f9aeb3ed2d061b77330a9c4b', '10a0c8c72a742121f30d39cdeede5c35',
    'd8df360673f0f71891abb644f8978822', '2970037ddd43de9697b76db73e8f5d44',
    'b4583db643d9b12ffc44d8707043adcc', '580c04d202388b9e9f4e1b01f8e0730c',
    'defe88289f27f44721f2f5ab531d6d70', '6448460379d947aa784efe481b965caa');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if h is not null and md5(pg_get_functiondef(h)) <> '76f117f5b404341d4e47383b8dcab442' then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_erase_customer_records(uuid,uuid) definition';
  end if;
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then
    null;   -- already restored
  elsif known ? v then
    d := replace(d, old_text, new_text);
    if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected restored zella_erase_customer definition'; end if;
    execute d;
  else
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_erase_customer(uuid,uuid) definition';
  end if;
end $$;
-- zella_fulfil_data_rights_request back to production's version
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_fulfil_data_rights_request(uuid,text)');
  old_text constant text := $o$note = case when r.kind = 'erase' then null else coalesce(left(p_note, 1000), note) end where id = r.id;$o$;
  new_text constant text := $n$note = coalesce(left(p_note, 1000), note) where id = r.id;$n$;
  known constant jsonb := jsonb_build_object('1c641c8d8181871e4cbf6755f1c378c0', 'ba75daeee40c586aa63d36f6a0ed57a6');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_fulfil_data_rights_request(uuid,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already restored
  if not known ? v then raise exception 'ROLLBACK_DRIFT: unexpected public.zella_fulfil_data_rights_request(uuid,text) definition'; end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected restored zella_fulfil_data_rights_request definition'; end if;
  execute d;
end $$;
set local client_min_messages = warning;
drop function if exists public.zella_erase_customer_records(uuid, uuid);
commit;
