-- Rollback of sql/zella_callback_customer.sql: exact. zella_create_callback and zella_ai_voice go back to the definitions that file found (from zella_function_archive), the old index callbacks_one_live_idx comes
-- back, callbacks_one_live_customer_idx goes, the combine trigger zella_callback_combine, its function and zella_callback_key_lock go, and the column callbacks.contact_unverified is dropped (it only said which
-- unknown callers' callbacks never merge). No other callback data changes.
-- Refuses (ROLLBACK_DRIFT) if a function is neither that file's version nor one it found, or its archived copy isn't what
-- that file found. Refuses (CALLBACKS_SPLIT) while two live callbacks share a business, number and reason (two customers
-- on one number, or an unknown caller's said number): the old index can't hold them, and a rollback never changes
-- customer data; a person closes or merges one first. After it, a second customer's request on a number is merged into
-- the first again, the receptionist links callbacks from a number the caller says, and a customer merge skips colliding
-- callbacks again (the gaps that file closed).
-- Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  r record; cur text; a record;
begin
  if to_regclass('public.zella_callback_unverified_backfill') is not null then
    raise exception 'ROLLBACK_BLOCKED: roll back sql/zella_callback_customer_backfill.sql first (sql/rollback/zella_callback_customer_backfill_rollback.sql). Nothing was changed.';
  end if;
  for r in select * from (values
      ('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)',
       array['f9221c13455723bc762b3f20587c5f17', 'd64861c5e50e9318f02336baebd4c7e8', '0e45263acc10c0b8fbbee012f15d9f5f', 'dc595ffe39f620c988125a160e835403'],
       array['2f0ec416cdca5b5a4ce95da519aec87c', '2bcb99c9640b5d888c66b6b07a7d3c8c', '13d6a8088bad6afc6b8960c3ebe0cb40', 'efdda55139ad6c74aba9f5150f573d18']),
      ('public.zella_ai_voice(text,uuid,text,jsonb)',
       array['fa8c14221eccf54a589ad2b1e43dce8f', '6a0e0618bb735d5b4645b212e7261f1f', 'b91f68de5f1669bb2678902c9db448a3'],
       array['cf2dacc9d7958f11191ad1307821428c', '45d405b31af1e3115ab2bbabd7ca8296', '84dc18a8196ec588cd2b9141eda69f60'])
  ) x(sig, froms, tos)
  loop
    cur := md5(pg_get_functiondef(r.sig::regprocedure));
    if cur = any (r.froms) then continue; end if;   -- already the original
    if not cur = any (r.tos) then raise exception 'ROLLBACK_DRIFT: % is not the version zella_callback_customer.sql made', r.sig; end if;
    select * into a from public.zella_function_archive where migration = 'zella_callback_customer' and signature = r.sig;
    if a.definition is null or md5(a.definition) <> a.definition_md5 or a.definition_md5 <> r.froms[array_position(r.tos, cur)] then
      raise exception 'ROLLBACK_DRIFT: the archived % is not the definition zella_callback_customer.sql found', r.sig;
    end if;
  end loop;
  if (to_regprocedure('public.zella_callback_combine_trg()') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_callback_combine_trg()'))) <> '1bcfad54dc53e965a68a734c121f4526')
     or (to_regprocedure('public.zella_callback_key_lock(uuid,text,text,uuid)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_callback_key_lock(uuid,text,text,uuid)'))) <> '502e805307a2948682eb21b4b9366f4e')
     or exists (select 1 from pg_trigger where tgrelid = 'public.callbacks'::regclass and tgname = 'zella_callback_combine'
                  and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_callback_combine BEFORE UPDATE OF customer_id ON public.callbacks FOR EACH ROW EXECUTE FUNCTION zella_callback_combine_trg()') then
    raise exception 'ROLLBACK_DRIFT: zella_callback_combine is not the trigger zella_callback_customer.sql made';
  end if;
  if to_regclass('public.callbacks_one_live_customer_idx') is not null and exists (
       select 1 from public.callbacks where contact_number is not null and public.zella_digits(contact_number) is not null
          and status not in ('completed', 'cancelled', 'needs_review')   -- no digits: never in either index (CodeAnt on #725)
        group by business_id, public.zella_digits(contact_number), reason having count(*) > 1) then
    raise exception 'CALLBACKS_SPLIT: two live callbacks share a business, number and reason (two customers on one number, or an unknown caller''s said number); close or merge one first. Nothing was changed.';
  end if;
  for r in select * from (values
      ('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'),
      ('public.zella_ai_voice(text,uuid,text,jsonb)')) x(sig)
  loop
    select * into a from public.zella_function_archive where migration = 'zella_callback_customer' and signature = r.sig;
    if a.definition is not null and md5(pg_get_functiondef(r.sig::regprocedure)) <> a.definition_md5 then execute a.definition; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_callback_customer';
end $$;

drop trigger if exists zella_callback_combine on public.callbacks;
drop function if exists public.zella_callback_combine_trg();
drop function if exists public.zella_callback_key_lock(uuid, text, text, uuid);
create unique index if not exists callbacks_one_live_idx on public.callbacks (business_id, (public.zella_digits(contact_number)), reason)
  where contact_number is not null and status not in ('completed', 'cancelled', 'needs_review');
drop index if exists public.callbacks_one_live_customer_idx;
alter table public.callbacks drop column if exists contact_unverified;
commit;
