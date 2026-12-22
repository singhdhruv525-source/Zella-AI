-- Exact rollback of sql/zella_text_unknown.sql: drops the five functions it made, brings production's
-- zella_admin_messaging_overview and zella_message_policy_trg back from zella_function_archive, and production's
-- followup_tasks_status_check and followup_tasks_one_per_appointment_idx. Refuses, changing nothing: UNKNOWN_TEXTS while
-- a follow-up or a staff text is unknown (a person resolves those first; nothing recorded is deleted, DB-4);
-- ROLLBACK_DRIFT when a function, the check or the index is neither that file's version nor production's;
-- ROLLBACK_ARCHIVE when an archived original is missing or altered.
-- Roll the Follow-up Texts and Staff Texts workflows back first: they call the hold functions.
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare e record; a record; v_live text; v_con text; v_idx text;
begin
  v_con := (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.followup_tasks'::regclass and conname = 'followup_tasks_status_check');
  v_idx := pg_get_indexdef(to_regclass('public.followup_tasks_one_per_appointment_idx'));
  if v_con is null or v_con not in (
       'CHECK ((status = ANY (ARRAY[''pending''::text, ''in_progress''::text, ''done''::text, ''failed''::text, ''cancelled''::text, ''skipped''::text])))',
       'CHECK ((status = ANY (ARRAY[''pending''::text, ''in_progress''::text, ''done''::text, ''failed''::text, ''cancelled''::text, ''skipped''::text, ''unknown''::text])))') then
    raise exception 'ROLLBACK_DRIFT: followup_tasks_status_check changed since';
  end if;
  if v_idx is null or v_idx not in (
       $i$CREATE UNIQUE INDEX followup_tasks_one_per_appointment_idx ON public.followup_tasks USING btree (appointment_id, kind) WHERE ((appointment_id IS NOT NULL) AND (status = ANY (ARRAY['pending'::text, 'in_progress'::text])))$i$,
       $i$CREATE UNIQUE INDEX followup_tasks_one_per_appointment_idx ON public.followup_tasks USING btree (appointment_id, kind) WHERE ((appointment_id IS NOT NULL) AND (status = ANY (ARRAY['pending'::text, 'in_progress'::text, 'unknown'::text])))$i$) then
    raise exception 'ROLLBACK_DRIFT: followup_tasks_one_per_appointment_idx changed since';
  end if;
  lock table public.followup_tasks in share row exclusive mode;   -- nothing becomes unknown between the check and the end
  if exists (select 1 from public.followup_tasks where status = 'unknown')
     or exists (select 1 from public.sms_messages where status = 'queued' and metadata ->> 'send_unknown' = 'true') then
    raise exception 'UNKNOWN_TEXTS: a follow-up or a staff text is still unknown; a person records whether it was sent first';
  end if;
  for e in select * from (values
      ('public.zella_hold_followup_task(uuid,uuid,text,text)', '25fcc3c15a3d38c0a02bd566b04eea9c'),
      ('public.zella_hold_followup_task(uuid,text)', '73aef819ded0956a8aac89b998ae6ba6'),
      ('public.zella_followup_reconcile(uuid,boolean,text)', '83db0d3b723e73aeacc2d401ecf5a28e'),
      ('public.zella_hold_staff_text(uuid,text)', '67839a46fd92ad0c5e560925c144116d'),
      ('public.zella_staff_text_reconcile(uuid,boolean,text)', '6a40b639d3c0649b2d8207ca2de8a5f1')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then
      raise exception 'ROLLBACK_DRIFT: % changed since', e.sig;
    end if;
  end loop;
  for e in select * from (values
      ('public.zella_admin_messaging_overview(timestamptz,timestamptz)', 'b9f11dc598915131f450eaaa2fc7a02a', '1c95136a826b726c103d4b3941507608'),
      ('public.zella_message_policy_trg()', '9ac287b6881bfee997e0fd97eef428dc', '2674d2f58c42e96a38b9cae86f45e92a')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;   -- already production's
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_text_unknown' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_text_unknown';
  if v_con like '%''unknown''%' then
    alter table public.followup_tasks drop constraint followup_tasks_status_check;
    alter table public.followup_tasks add constraint followup_tasks_status_check
      check (status = any (array['pending', 'in_progress', 'done', 'failed', 'cancelled', 'skipped']));
  end if;
  if v_idx like '%''unknown''%' then
    drop index public.followup_tasks_one_per_appointment_idx;
    create unique index followup_tasks_one_per_appointment_idx on public.followup_tasks (appointment_id, kind)
      where appointment_id is not null and status in ('pending', 'in_progress');
  end if;
end $$;
drop function if exists public.zella_hold_followup_task(uuid,uuid,text,text);
drop function if exists public.zella_hold_followup_task(uuid,text);
drop function if exists public.zella_followup_reconcile(uuid,boolean,text);
drop function if exists public.zella_hold_staff_text(uuid,text);
drop function if exists public.zella_staff_text_reconcile(uuid,boolean,text);
commit;
