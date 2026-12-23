-- Zella Voice: staff work only on their own items, and only owners, Admins and managers assign (owner decisions D-91 and D-231;
--   TEN-9, UX-3, ARCHITECTURE §27; security finding R1-1, 23 Dec 2026).
-- WHY: the matrix was enforced for records only (sql/zella_private_record_access.sql, same pull request). A signed-in staff member
--   could give a lead to anyone (zella_assign_lead), take another person's callback (zella_reassign_callback) and close it
--   (zella_update_callback); and also cancel, move or log a call on it, finish another person's task, close another person's lead
--   (which cancels its callbacks), and write a lead's assignee straight into the customers table.
-- WHAT IT CHANGES, for a signed-in person below manager only:
--   ASSIGN_NOT_ALLOWED: zella_assign_lead, zella_reassign_callback, zella_update_callback with p_assign_to, zella_staff_create_task for
--     someone else, and a direct write of customers.assigned_to.
--   NOT_YOURS: zella_update_callback, zella_cancel_callback, zella_reschedule_callback and zella_record_callback_attempt on a callback
--     that isn't assigned to them, an unassigned one included (staff never claim, D-91); zella_complete_task,
--     zella_save_record and zella_set_record_status on an item assigned to someone else; zella_set_lead_stage to won or lost, and
--     the same by a direct write, on someone else's lead (the function also when it would cancel someone else's open callback).
--   Kept as §27 has it: staff still create and edit customers and leads, create records and tasks (for themselves or for nobody), and
--     work on tasks, records and leads that nobody is assigned to. That does not make them the assignee.
--   Owners, Admins, managers and server code (no signed-in person: the call workflow, the AI's tools, jobs, the assignment rules)
--     work as before. The assignment rules also still run when a staff member adds a lead.
-- NOT COVERED: appointments and dispatch jobs. They name a staff entry (staff_members), which has no link to a sign-in, so
--   the database can't tell whose job it is; §27 lets staff book and move appointments.
-- NEW: zella_staff_may_work(business, assignee, nobody_is_fine) (server only) and the trigger aa_zella_direct_lead_guard on customers,
--   which looks only at writes straight from the API (current_user), never at a function's, and runs before the other triggers.
-- VERSION GUARD (DB-3): each function is production's or this file's; originals in zella_function_archive. Read committed,
--   zella_schema_change lock, at most a 2 second wait for customers (AI-12), safe to run twice (DB-2). Grants unchanged; no row changes.
--   #690 (open) edits zella_record_callback_attempt too: whichever lands second is rebuilt on the other.
-- TESTS: tests/staff_own_work/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_staff_own_work_rollback.sql (exact).
-- DEPLOY: with the owner's approval (NN-4). The web app's part can ship before or after.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$ declare f record; begin
  for f in select * from (values ('public.zella_staff_may_work(uuid,uuid,boolean)', '15e4d3bbdf3d6bb36c2aae951c23f105'), ('public.zella_direct_lead_guard_trg()', '1d52a0ebe9108a5cd6dffa6654a2f6bc')) t(sig, mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.mine then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- May this signed-in person work on an item with this assignee? Owners, Admins, managers and server code: always. Staff: their own,
-- and, where p_nobody says so, one nobody is assigned to. The caller has already checked that the person may edit.
create or replace function public.zella_staff_may_work(p_business_id uuid, p_assigned_to uuid, p_nobody boolean) returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is null or public.zella_has_role(p_business_id, array['owner', 'admin', 'manager'])
      or coalesce(p_assigned_to = auth.uid(), p_nobody, false);
$$;
revoke execute on function public.zella_staff_may_work(uuid, uuid, boolean) from public, anon, authenticated;

-- A write straight from the API to customers (row security lets every member update their business's customers). Not security
-- definer on purpose: inside our own functions current_user is their owner, and those have their own checks.
create or replace function public.zella_direct_lead_guard_trg() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if public.zella_has_role(new.business_id, array['owner', 'admin', 'manager']) then return new; end if;
  if tg_op = 'INSERT' then
    if new.assigned_to is not null then raise exception 'ASSIGN_NOT_ALLOWED'; end if;
    return new;
  end if;
  if new.assigned_to is distinct from old.assigned_to then raise exception 'ASSIGN_NOT_ALLOWED'; end if;
  if new.lead_stage is distinct from old.lead_stage and new.lead_stage in ('won', 'lost')
     and old.assigned_to is not null and old.assigned_to is distinct from auth.uid() then raise exception 'NOT_YOURS'; end if;
  return new;
end $$;
revoke execute on function public.zella_direct_lead_guard_trg() from public, anon, authenticated;
create or replace trigger aa_zella_direct_lead_guard before insert or update on public.customers
  for each row execute function public.zella_direct_lead_guard_trg();

do $do$
declare e record; d text; v_live text; v_skip boolean := false;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for e in select * from (values
    (1, 'public.zella_assign_lead(uuid,uuid)', '949a9260cbf5f95ae88d01613c8b5978', '3470871965e0ea99d5872f73ef3bcbb2', true, true,
     $o$  if v_b is null or not public.zella_can_edit(v_b) then raise exception 'NOT_ALLOWED'; end if;
$o$,
     $n$  if v_b is null or not public.zella_can_edit(v_b) then raise exception 'NOT_ALLOWED'; end if;
  /* zella_staff_own_work (D-91, D-231) */ if not public.zella_has_role(v_b, array['owner','admin','manager']) then raise exception 'ASSIGN_NOT_ALLOWED'; end if;
$n$),
    (2, 'public.zella_reassign_callback(uuid,uuid)', '11428e212deb216c43129ebafb69a030', '4aa99572cbe9d523cf7235172add910b', true, true,
     $o$  if not public.zella_has_role(cb.business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
$o$,
     $n$  if not public.zella_has_role(cb.business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
  /* zella_staff_own_work (D-91, D-231) */ if not public.zella_has_role(cb.business_id, array['owner','admin','manager']) then raise exception 'ASSIGN_NOT_ALLOWED'; end if;
$n$),
    (3, 'public.zella_update_callback(uuid,text,text,timestamp with time zone,uuid)', '0e9dff4581a2b252b39ddc99e006a3a5', '1874795c125e8ab7af2ca67b00c22a84', true, true,
     $o$  if not found or not public.zella_can_edit(v_cb.business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$,
     $n$  if not found or not public.zella_can_edit(v_cb.business_id) then raise exception 'NOT_ALLOWED'; end if;
  /* zella_staff_own_work (D-91, D-231) */ if p_assign_to is not null and not public.zella_has_role(v_cb.business_id, array['owner','admin','manager']) then raise exception 'ASSIGN_NOT_ALLOWED'; end if;
  if not public.zella_staff_may_work(v_cb.business_id, v_cb.assigned_to, false) then raise exception 'NOT_YOURS'; end if;
$n$),
    (4, 'public.zella_cancel_callback(uuid,text)', 'c58db24f13ac44582d9e8a64111a2d7f', '9dc375c8f218033d7a8d6c25b6ed39ef', true, false,
     $o$  select * into cb from public.callbacks where id = p_callback_id;
$o$,
     $n$  select * into cb from public.callbacks where id = p_callback_id for update;
$n$),
    (5, 'public.zella_cancel_callback(uuid,text)', 'c58db24f13ac44582d9e8a64111a2d7f', '9dc375c8f218033d7a8d6c25b6ed39ef', false, true,
     $o$  if not public.zella_has_role(cb.business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
$o$,
     $n$  if not public.zella_has_role(cb.business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
  /* zella_staff_own_work (D-91, D-231) */ if not public.zella_staff_may_work(cb.business_id, cb.assigned_to, false) then raise exception 'NOT_YOURS'; end if;
$n$),
    (6, 'public.zella_reschedule_callback(uuid,timestamp with time zone)', 'd8ff0b7680b60164fb79f0c61b12c1c7', '6ae133e00398f30ed2bbf328726726e1', true, false,
     $o$  select * into cb from public.callbacks where id = p_callback_id;
$o$,
     $n$  select * into cb from public.callbacks where id = p_callback_id for update;
$n$),
    (7, 'public.zella_reschedule_callback(uuid,timestamp with time zone)', 'd8ff0b7680b60164fb79f0c61b12c1c7', '6ae133e00398f30ed2bbf328726726e1', false, true,
     $o$  if not public.zella_has_role(cb.business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
$o$,
     $n$  if not public.zella_has_role(cb.business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
  /* zella_staff_own_work (D-91, D-231) */ if not public.zella_staff_may_work(cb.business_id, cb.assigned_to, false) then raise exception 'NOT_YOURS'; end if;
$n$),
    (8, 'public.zella_record_callback_attempt(uuid,text,text,text,text)', '27cd1c73299d6a92ea83394910abcc52', '21b68b0b0a694fb52b3599b98fbe820c', true, true,
     $o$  if v_uid is not null and not public.zella_can_edit(v_cb.business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$,
     $n$  if v_uid is not null and not public.zella_can_edit(v_cb.business_id) then raise exception 'NOT_ALLOWED'; end if;
  /* zella_staff_own_work (D-91, D-231) */ if not public.zella_staff_may_work(v_cb.business_id, v_cb.assigned_to, false) then raise exception 'NOT_YOURS'; end if;
$n$),
    (9, 'public.zella_complete_task(uuid,boolean)', '8058491db270cb103e8309506a7e7219', '4fc8bea9c483d6c7928823ce9b5ae8ad', true, false,
     $o$declare v_b uuid;$o$,
     $n$declare v_b uuid; v_to uuid;$n$),
    (10, 'public.zella_complete_task(uuid,boolean)', '8058491db270cb103e8309506a7e7219', '4fc8bea9c483d6c7928823ce9b5ae8ad', false, false,
     $o$  select business_id into v_b from public.crm_tasks where id = p_task_id;
$o$,
     $n$  select business_id, assigned_to into v_b, v_to from public.crm_tasks where id = p_task_id for update;
$n$),
    (11, 'public.zella_complete_task(uuid,boolean)', '8058491db270cb103e8309506a7e7219', '4fc8bea9c483d6c7928823ce9b5ae8ad', false, true,
     $o$  if v_b is null or not public.zella_can_edit(v_b) then raise exception 'NOT_ALLOWED'; end if;
$o$,
     $n$  if v_b is null or not public.zella_can_edit(v_b) then raise exception 'NOT_ALLOWED'; end if;
  /* zella_staff_own_work (D-91, D-231) */ if not public.zella_staff_may_work(v_b, v_to, true) then raise exception 'NOT_YOURS'; end if;
$n$),
    (12, 'public.zella_staff_create_task(uuid,uuid,text,timestamp with time zone,uuid,text)', 'b550e0111249374709028c1606ef0e62', 'e7bffa9e450471caba89a459fa738611', true, true,
     $o$  if not public.zella_can_edit(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$,
     $n$  if not public.zella_can_edit(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  /* zella_staff_own_work (D-91, D-231) */ if not public.zella_staff_may_work(p_business_id, p_assigned_to, true) then raise exception 'ASSIGN_NOT_ALLOWED'; end if;
$n$),
    (13, 'public.zella_set_lead_stage(uuid,text,text,integer)', 'e79ad9299b15b3da4ee4ca7843e4d14c', 'd50314a861fe3ed28bef3085d7471143', true, true,
     $o$  if c.lead_stage is not distinct from p_stage then return p_stage; end if;
$o$,
     $n$  if c.lead_stage is not distinct from p_stage then return p_stage; end if;
  /* zella_staff_own_work (D-91, D-231): closing a lead also cancels its open callbacks, so staff close neither someone else's lead nor someone else's callback */
  if p_stage in ('won', 'lost') and (not public.zella_staff_may_work(c.business_id, c.assigned_to, true)
      or exists (select 1 from public.callbacks b where b.customer_id = c.id and b.business_id = c.business_id and b.status not in ('completed', 'cancelled')
                   and not public.zella_staff_may_work(c.business_id, b.assigned_to, true))) then raise exception 'NOT_YOURS'; end if;
$n$),
    (14, 'public.zella_save_record(uuid,text,uuid,text,text,uuid,uuid,timestamp with time zone,jsonb)', '422ff496e39e21b31959082967da6357', 'cdcfee1d5964ea19edd91db901ac92aa', true, true,
     $o$  if not public.zella_can_edit(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$,
     $n$  if not public.zella_can_edit(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  /* zella_staff_own_work (D-91, D-231): the row is locked, so an assignment made at the same moment is seen */
  if p_id is not null then
    perform 1 from public.crm_records r where r.id = p_id and r.business_id = p_business_id for update;
    if exists (select 1 from public.crm_records r where r.id = p_id and r.business_id = p_business_id
                 and not public.zella_staff_may_work(p_business_id, r.assigned_to, true)) then raise exception 'NOT_YOURS'; end if;
  end if;
$n$),
    (15, 'public.zella_set_record_status(uuid,text,text)', 'dfb175b08d68f1cddbc0ff1a5e3a981c', '738f90593bdbb0f26ce45b6d2dfda191', true, true,
     $o$  if not found or not public.zella_can_edit(r.business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$,
     $n$  if not found or not public.zella_can_edit(r.business_id) then raise exception 'NOT_ALLOWED'; end if;
  /* zella_staff_own_work (D-91, D-231) */ if not public.zella_staff_may_work(r.business_id, r.assigned_to, true) then raise exception 'NOT_YOURS'; end if;
$n$)) v(n, sig, base, want, first, last, o, w) order by n loop
    if e.first then
      if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
      d := pg_get_functiondef(e.sig::regprocedure);
      v_live := md5(d);
      v_skip := v_live = e.want;   -- already this file's
      if not v_skip then
        if v_live <> e.base then raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', e.sig, v_live; end if;
        insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_staff_own_work', e.sig, d, v_live)
        on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
      end if;
    end if;
    continue when v_skip;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
    d := replace(d, e.o, e.w);
    if e.last then
      execute d;
      if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then raise exception 'PATCH_FAILED: % (md5 %)', e.sig, md5(pg_get_functiondef(e.sig::regprocedure)); end if;
    end if;
  end loop;
end $do$;
commit;
