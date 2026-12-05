-- Rollback of sql/zella_inbound_email_sender.sql: puts back production's zella_receive_inbound_email exactly (md5
-- 1f3faa7e6a9fe868b8fd87c4cf22c880) from zella_function_archive. This brings back the loose From parse (a customer's
-- address in a display name counts as the sender), so pause the inbound email worker first if that matters.
-- Changes no messages, conversations or consent records. Safe to run twice. Refuses on drift (ROLLBACK_DRIFT).
-- Run with sql/rollback/run.sh.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  sig constant text := 'public.zella_receive_inbound_email(text,jsonb)';
  prod_md5 constant text := '1f3faa7e6a9fe868b8fd87c4cf22c880';
  new_md5 constant text := '6a50df0218c690b415494d843fbacdcc';
  cur_md5 text := md5(pg_get_functiondef(to_regprocedure(sig)));
  prior_def text;
begin
  select definition into prior_def from public.zella_function_archive
    where migration = 'zella_inbound_email_sender' and signature = sig;
  if not found and cur_md5 = prod_md5 then return; end if;   -- never applied, or already rolled back
  if not found then
    raise exception 'ROLLBACK_DRIFT: % has no archived version from this migration (md5 %)', sig, cur_md5;
  end if;
  if md5(prior_def) is distinct from prod_md5 or cur_md5 is distinct from new_md5 then
    raise exception 'ROLLBACK_DRIFT: % is not the version this migration installed (md5 %)', sig, cur_md5;
  end if;
  execute prior_def;
  if md5(pg_get_functiondef(to_regprocedure(sig))) is distinct from prod_md5 then
    raise exception 'ROLLBACK_DRIFT: % did not return to production''s version', sig;
  end if;
  delete from public.zella_function_archive where migration = 'zella_inbound_email_sender' and signature = sig;
end $$;
commit;
