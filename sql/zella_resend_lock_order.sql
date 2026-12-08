-- Zella Voice: Send again and Invite on one business can't deadlock (owner approved 5 Dec 2026; DB-9, REL-1).
-- What broke: zella_invite_staff counts the business's invitation limits hour first, then day (invite:business:<id>:h,
--   then :d). zella_staff_invite_resend (sql/zella_invite_email_gate.sql, D-199) counted day first, then hour. Each count
--   locks its rate_limits row until the transaction ends, so an Invite and a Send again on the same business at the same
--   moment could each hold one row and wait for the other: Postgres then cancels one of them ("deadlock detected"), and
--   that person's Invite or Send again fails with an error.
-- The fix: zella_staff_invite_resend counts the hour limit first, then the day limit, the same order as
--   zella_invite_staff. Nothing else changes: the same limits, the same codes, the same rollback of every counter on a
--   refusal, the switch under its lock, the role check against the invitation's own business.
-- Who can do what after it: unchanged (server only, service_role).
-- Version guard (DB-3): zella_staff_invite_resend must be main's version (md5 315b080ec6b9ba43e0ddb1c5b4ebfc0b, from
--   sql/zella_invite_email_gate.sql) or this file's; anything else VERSION_MISMATCH and nothing changes. The replaced
--   version is archived (zella_function_archive). Read committed only, under the zella_schema_change lock. Safe to run
--   twice (DB-2).
-- Dependencies: sql/zella_invite_email_gate.sql (built, not applied): apply it first. Re-running that file after this
--   one refuses (its guard wants its own version of this function), so it needs no re-run.
-- Verify: tests/resend_lock_order/run.sh. Rollback: sql/rollback/zella_resend_lock_order_rollback.sql (exact).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $do$
declare
  sig constant text := 'public.zella_staff_invite_resend(uuid,uuid,jsonb)';
  old_md5 constant text := '315b080ec6b9ba43e0ddb1c5b4ebfc0b';
  new_md5 constant text := 'f75b284281cd3e9b2abaa5cd0bdd2ec5';
  old_block constant text := $blk$  -- the day limit on the business's own day once zella_date_cosmetics.sql gives zella_rate_limit_day (as its
  -- zella_resend_invitation does), until then the rolling day production's does (CodeAnt on #704)
  if to_regprocedure('public.zella_rate_limit_day(text,integer,uuid)') is not null then
    -- called by name at run time: the helper may not exist when this function is made
    execute 'select public.zella_rate_limit_day($1, 60, $2)' into v_day using 'invite:business:' || i.business_id::text || ':d', i.business_id;
  else
    v_day := public.zella_rate_limit('invite:business:' || i.business_id::text || ':d', 60, 86400);
  end if;
  if not public.zella_rate_limit('invite:business:' || i.business_id::text || ':h', 20, 3600) or not v_day then
    raise exception 'TOO_MANY_INVITES';
  end if;
$blk$;
  new_block constant text := $blk$  -- the hour limit, then the day limit: the order zella_invite_staff counts them in, so an Invite and a Send again on
  -- one business never hold one counter each and wait for the other (a deadlock; zella_resend_lock_order.sql)
  if not public.zella_rate_limit('invite:business:' || i.business_id::text || ':h', 20, 3600) then
    raise exception 'TOO_MANY_INVITES';
  end if;
  -- the day limit on the business's own day once zella_date_cosmetics.sql gives zella_rate_limit_day (as its
  -- zella_resend_invitation does), until then the rolling day production's does (CodeAnt on #704)
  if to_regprocedure('public.zella_rate_limit_day(text,integer,uuid)') is not null then
    -- called by name at run time: the helper may not exist when this function is made
    execute 'select public.zella_rate_limit_day($1, 60, $2)' into v_day using 'invite:business:' || i.business_id::text || ':d', i.business_id;
  else
    v_day := public.zella_rate_limit('invite:business:' || i.business_id::text || ':d', 60, 86400);
  end if;
  if not v_day then
    raise exception 'TOO_MANY_INVITES';
  end if;
$blk$;
  cur text; cur_md5 text; new_def text;
begin
  if to_regprocedure(sig) is null then raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_invite_email_gate.sql first)', sig; end if;
  cur := pg_get_functiondef(to_regprocedure(sig)); cur_md5 := md5(cur);
  if cur_md5 = new_md5 then return; end if;   -- already applied
  if cur_md5 <> old_md5 then raise exception 'VERSION_MISMATCH: % is not main''s version (md5 %)', sig, cur_md5; end if;
  new_def := replace(cur, old_block, new_block);
  if md5(new_def) <> new_md5 then raise exception 'VERSION_MISMATCH: % did not change as this file expects', sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_resend_lock_order', sig, cur, cur_md5) on conflict (migration, signature) do nothing;
  execute new_def;
end $do$;
commit;
