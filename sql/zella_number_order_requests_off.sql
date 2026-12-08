-- Zella Voice: number requests while ordering is off (owner decisions A1 and A4, 1 Dec 2026; #169 rebuild R1,
-- docs/admin/PR169_REBUILD_PLAN.md; rules NN-3, ARC-8, DB-12).
-- Purpose: a request for a number is recorded whether or not number ordering is on (the requested row and its audit
-- row, as before). It never buys anything. Placing an order stays refused while the switch is off, now in the database
-- too, not only in the edge function.
--   zella_number_order_request: the answer adds ordering_enabled (number_orders_enabled is true), so the admin is told
--     ordering is off. Nothing else changes; the result is the version sql/zella_business_addons.sql already accepts.
--   zella_number_order_claim (the step just before a provider is called): refuses ORDERS_OFF while
--     number_orders_enabled isn't true (a missing setting counts as off, SEC-9), after the owner check and before
--     anything is read or changed. The owner or the partner who approved still places it (D-80), as before.
--     The switch's row is read FOR SHARE, held until the claim commits (CodeAnt on #401): zella_live_switch_off locks
--     that row FOR UPDATE and updates it, so the two take turns. A claim during an off in progress waits and is then
--     refused; an off during a claim in progress waits for it. An order whose claim committed before the off (status
--     placing) is already on its way to the provider: the off stops every claim after it, not one already made.
-- Who can do what after it: unchanged. Both functions are server only (service_role) and check the admin id the edge
-- passes: telephony.manage asks; the owner or the partner (zella_platform_is_approver) decides and places.
-- Dependencies: sql/zella_number_order_approvers.sql (built, not applied), whose claim this file changes; apply that
-- first. zella_number_order_request is production's version (sql/zella_number_orders.sql, applied).
-- Version guard (DB-3, DB-7): each function must be the version written against (md5 of pg_get_functiondef) or this
-- file's; each is archived in zella_function_archive first, changed by one exact text replacement and checked after;
-- otherwise VERSION_MISMATCH and nothing changes. A re-run with this file's version in place checks that the archived
-- original is exactly the paired one (its stored md5 and the md5 of its text); an archive row left with the earlier
-- version in place is refused, never overwritten. Read committed only, under the zella_schema_change lock. Safe to run
-- twice (DB-2).
-- Verify: tests/number_orders_off/run.sh;
--   select md5(pg_get_functiondef('public.zella_number_order_claim(uuid,uuid)'::regprocedure)); (ff2d0d849b23ec127366d02e034a5901)
-- Rollback: sql/rollback/zella_number_order_requests_off_rollback.sql (restores both exactly from the archive; keeps every
-- order and audit row). Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record; d text; h text; a record;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for f in select * from (values
      ('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)', '6b077df156b56b6b2f12e89b926ff295', '7eeb98fcab1d72c99222738cb3273031',
       $o$jsonb_build_object('repeated', true);$o$,
       $n$jsonb_build_object('repeated', true, 'ordering_enabled', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false));$n$,
       $o$jsonb_build_object('repeated', false);$o$,
       $n$jsonb_build_object('repeated', false, 'ordering_enabled', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false));$n$),
      ('public.zella_number_order_claim(uuid,uuid)', 'a1a434572c60e6295af080c577150026', 'ff2d0d849b23ec127366d02e034a5901',
       $o$  select * into o from public.number_orders where id = p_id;$o$,
       $n$  -- owner decision A4: nothing is placed while number ordering is off (ARC-8). The switch's row is read FOR SHARE
  -- and held until this claim commits: zella_live_switch_off locks and updates that row, so a claim during an off in
  -- progress waits and then reads it off, and an off never commits between this read and the placing (CodeAnt on #401)
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled' for share), false) is not true then
    raise exception 'ORDERS_OFF';
  end if;
  select * into o from public.number_orders where id = p_id;$n$,
       null, null)) v(sig, old_md5, new_md5, o1, n1, o2, n2) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(f.sig::regprocedure); h := md5(d);
    select definition, definition_md5 into a from public.zella_function_archive
     where migration = 'zella_number_order_requests_off' and signature = f.sig;
    if h = f.new_md5 then
      -- already this file's: a re-run changes nothing, and only while the archived original is exactly the paired one
      -- (its stored md5 and the md5 of its text), so the rollback can still restore it
      if not found or a.definition_md5 is distinct from f.old_md5 or md5(a.definition) is distinct from f.old_md5 then
        raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or is not %', f.sig, f.old_md5;
      end if;
      continue;
    end if;
    if h <> f.old_md5 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', f.sig, h; end if;
    if found then   -- an archive row with the earlier version in place: never overwritten, never trusted
      raise exception 'VERSION_MISMATCH: an archived copy of % from this file is already there, but the function is not this file''s version', f.sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_number_order_requests_off', f.sig, d, h);
    d := replace(d, f.o1, f.n1);
    if f.o2 is not null then d := replace(d, f.o2, f.n2); end if;
    execute d;
    h := md5(pg_get_functiondef(f.sig::regprocedure));
    if h <> f.new_md5 then raise exception 'PATCH_FAILED: % (md5 % after the change, not %)', f.sig, h, f.new_md5; end if;
  end loop;
end $$;
commit;
