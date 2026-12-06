-- Zella Voice: at most one after-visit check-in per visit, for every business (owner decision PL7, 5 Dec 2026, D-104;
-- COM-4: "one after-visit check-in per visit", a ceiling no plan or business setting raises; AUT-4; DB-3; DB-5).
-- WHY: docs/admin/PLAN_LIMITS_AUDIT.md section 3.3 and section 4 row 3. A business could save after_visit = 'all'
-- (zella_message_courtesy.sql), which sent every after-visit check-in. And with 'one', the check counted one check-in
-- per customer inside check_in_hours (12 to 168), so a visit's feedback request and its post-visit follow-up 72 hours
-- later both went when the window was shorter: two check-ins for one visit.
-- WHAT CHANGES (five functions, by exact text replacement, each guarded by md5, and one new trigger):
--   zella_set_message_policy  after_visit accepts only 'one'; 'all' is refused with BAD_POLICY: after_visit (the
--                             choice that allows more is removed; no screen offers it today).
--   zella_message_policy_for  the business's policy always reads after_visit = 'one' (the ceiling is applied last, so
--                             a saved 'all' or an industry default can't raise it); the app's read shows what happens.
--   zella_message_policy_trg  a check-in is held back (skipped, outcome 'policy', the same reason as before) when the
--                             same visit (appointment) already had one, pending, in progress or done, at any time; the
--                             per customer window (check_in_hours) still applies on top. It no longer reads
--                             after_visit, so no saved value can turn the rule off. It first takes a lock per
--                             customer (pg_advisory_xact_lock), so two check-ins written at the same moment are
--                             decided one after the other and the second sees the first (DB-8).
--   zella_industry_act        an industry "after a visit" automation's check-in (record_status_update, "your visit")
--                             is queued with the visit it is about (appointment_id), when the automation's entity is
--                             a booking of the same customer in the same business (TEN-5); before, it had none, so a later check-in for
--                             that visit passed once the window ended (CodeAnt P1 on #285). Other automations are
--                             unchanged (their entity is a record, never a booking).
--   zella_decide_draft        the same automation in draft mode: the approved draft is queued with that visit and the
--                             same "your visit" title, so it counts as the visit's check-in (CodeAnt P1 on #285).
--   zella_checkin_retry (new trigger, BEFORE UPDATE of status on followup_tasks, failed to pending): a retried check-in
--                             whose visit had another check-in since is refused (NOT_RETRYABLE, nothing changes).
--                             A trigger or function of that name that differs from this file's is refused
--                             (VERSION_MISMATCH), never replaced.
-- DATA: none rewritten (DB-5). A business that saved 'all' keeps that value in businesses.setup_data.message_policy;
--   it no longer has any effect. The read only count is in docs/admin/DEPLOY_ORDER.md ("Contact ceiling").
-- WHO CAN DO WHAT AFTER: unchanged. Owners and admins of the business change its message policy (without 'all');
--   members read it; the trigger runs for every path that queues a customer message.
-- VERSION GUARD (DB-3): each function must be production's version (md5 of pg_get_functiondef below: from
--   sql/zella_message_courtesy.sql, the trigger's reason as sql/zella_writing_cleanup.sql words it)
--   or already this file's, else VERSION_MISMATCH and nothing changes. The production versions are kept in
--   zella_function_archive for the rollback. Safe to run twice (DB-2).
-- VERIFY: select oid::regprocedure, md5(pg_get_functiondef(oid)) from pg_proc where proname in
--   ('zella_set_message_policy', 'zella_message_policy_for', 'zella_message_policy_trg', 'zella_industry_act');
--   expected after it: zella_set_message_policy 40f96c7d75ab54dfadfbe4fa12adad40, zella_message_policy_for
--   7d18a3a1bf6afe61bb55a30cf6adcffa, zella_message_policy_trg caa9a0d8645599515d3955600369e130,
--   zella_industry_act e820cf619836e772b6e47d0c50a4c88f.
-- TESTS: tests/checkins_one_per_visit/run.sh. ROLLBACK: sql/rollback/zella_checkins_one_per_visit_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4). Changes what customers receive once texting is
-- live: fewer check-in texts, never more.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  r record; d text; n text;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for r in select * from (values
    ('public.zella_set_message_policy(uuid,jsonb)', '22075bca35a4e9856819ecb435b67f4a', '40f96c7d75ab54dfadfbe4fa12adad40',
     $o$or (k = 'after_visit' and v #>> '{}' in ('one', 'all'))$o$,
     $n$or (k = 'after_visit' and v #>> '{}' = 'one')   /* zella_checkins_one_per_visit: COM-4, at most one per visit */$n$,
     null, null),
    ('public.zella_message_policy_for(uuid)', '02bc16a9b6f66c7f6e7bf8fb88793ddc', '7d18a3a1bf6afe61bb55a30cf6adcffa',
     $o$jsonb_typeof(setup_data -> 'message_policy') = 'object'), '{}'::jsonb) $o$,
     $n$jsonb_typeof(setup_data -> 'message_policy') = 'object'), '{}'::jsonb)
         || '{"after_visit":"one"}'::jsonb   /* zella_checkins_one_per_visit: the COM-4 ceiling, applied last */ $n$,
     null, null),
    ('public.zella_message_policy_trg()', '9ac287b6881bfee997e0fd97eef428dc', 'caa9a0d8645599515d3955600369e130',
     $o$elsif v_checkin and p ->> 'after_visit' = 'one' and exists (
          select 1 from public.followup_tasks f
           where f.customer_id = new.customer_id and f.business_id = new.business_id and f.status in ('pending', 'in_progress', 'done')
             and f.created_at > now() - make_interval(hours => greatest(12, least(168, coalesce((p ->> 'check_in_hours')::int, 36))))$o$,
     $n$elsif v_checkin and exists (   /* zella_checkins_one_per_visit: one per visit (COM-4), whatever the saved setting */
          select 1 from public.followup_tasks f
           where f.customer_id = new.customer_id and f.business_id = new.business_id and f.status in ('pending', 'in_progress', 'done')
             and (f.created_at > now() - make_interval(hours => greatest(12, least(168, coalesce((p ->> 'check_in_hours')::int, 36))))
                  or (new.appointment_id is not null and f.appointment_id = new.appointment_id))$n$,
     $o$  if new.kind = 'welcome_new_customer' and p ->> 'welcome' = 'off' then$o$,
     $n$  if v_checkin then   /* zella_checkins_one_per_visit (DB-8): one customer's check-ins are decided one at a time */
    perform pg_advisory_xact_lock(hashtextextended('zella_checkin:' || new.business_id::text || ':' || new.customer_id::text, 0));
  end if;
  if new.kind = 'welcome_new_customer' and p ->> 'welcome' = 'off' then$n$),
    ('public.zella_industry_act(uuid,jsonb,uuid,uuid,text,text,uuid)', '3c9078e8cad42cc952a9c94c96868b81', 'e820cf619836e772b6e47d0c50a4c88f',
     $o$make_interval(mins => greatest(1, coalesce((p_rule ->> 'delay_minutes')::int, 1))), null, interval '0');$o$,
     $n$make_interval(mins => greatest(1, coalesce((p_rule ->> 'delay_minutes')::int, 1))),
          (select ap.id from public.appointments ap where ap.id = p_entity and ap.business_id = p_biz and ap.customer_id = p_cust),   /* zella_checkins_one_per_visit: the visit, when the entity is this customer's booking in this business (COM-4, TEN-5) */
          interval '0');$n$,
     null, null),
    ('public.zella_decide_draft(uuid,boolean,text)', '7b92fc3ca810755ab48ffe626cbaf2e2', '61d986701c23dd0d24014371202c63f8',
     $o$declare d public.message_drafts; v_body text; v_id uuid;$o$,
     $n$declare d public.message_drafts; v_body text; v_id uuid; v_visit uuid;$n$,
     $o$    v_id := public.zella_queue_customer_message(d.business_id, d.customer_id, 'record_status_update',
              jsonb_build_object('status_line', v_body, 'status', 'draft', 'record_title', ''), interval '0', null, interval '0');
$o$,
     $n$    -- zella_checkins_one_per_visit (COM-4): an after-visit draft, whose entity is this customer's booking, is that visit's check-in
    v_visit := (select ap.id from public.appointments ap where ap.id = d.entity_id and ap.business_id = d.business_id and ap.customer_id = d.customer_id);
    v_id := public.zella_queue_customer_message(d.business_id, d.customer_id, 'record_status_update',
              jsonb_build_object('status_line', v_body, 'status', 'draft', 'record_title', case when v_visit is not null then 'your visit' else '' end), interval '0', v_visit, interval '0');
$n$)
  ) v(sig, source_md5, target_md5, old_text, new_text, old_text2, new_text2)
  loop
    if to_regprocedure(r.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', r.sig; end if;
    d := pg_get_functiondef(r.sig::regprocedure);
    if md5(d) = r.target_md5 then continue; end if;
    n := replace(d, r.old_text, r.new_text);
    if r.old_text2 is not null then n := replace(n, r.old_text2, r.new_text2); end if;
    if md5(d) <> r.source_md5 or md5(n) <> r.target_md5 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', r.sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_checkins_one_per_visit', r.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute n;
  end loop;
end $$;
-- A failed check-in put back to pending (zella_admin_message_retry) passes no insert trigger, so it is checked here: when
-- its visit has had another check-in since (pending, in progress or done), the retry is refused and nothing changes
-- (CodeAnt P1 on #285). The same customer lock as the insert path, so the two are decided one at a time.
do $$
declare f regprocedure := to_regprocedure('public.zella_checkin_retry_trg()');
  -- the retry trigger as this file creates it, and that it is on (tgenabled O)
  want_trigger constant text := 'CREATE TRIGGER zella_checkin_retry BEFORE UPDATE OF status ON public.followup_tasks FOR EACH ROW WHEN (((old.status = ''failed''::text) AND (new.status = ''pending''::text))) EXECUTE FUNCTION zella_checkin_retry_trg()|O';
begin
  if f is not null and md5(pg_get_functiondef(f)) <> 'db50b52e5c825d5a7a986c1e0f60b9dd' then
    raise exception 'VERSION_MISMATCH: zella_checkin_retry_trg exists and is not this file''s version';
  end if;
  if f is not null then
    -- the trigger too (CodeAnt P2 on #285): replaced only when it is exactly this file's, attached once, and switched on
    if exists (select 1 from pg_trigger t where t.tgfoid = f and not (t.tgrelid = 'public.followup_tasks'::regclass and t.tgname = 'zella_checkin_retry'))
       or coalesce((select replace(pg_get_triggerdef(t.oid), 'EXECUTE FUNCTION public.', 'EXECUTE FUNCTION ') || '|' || t.tgenabled::text
                      from pg_trigger t where t.tgrelid = 'public.followup_tasks'::regclass and t.tgname = 'zella_checkin_retry'),
                   want_trigger) <> want_trigger then
      raise exception 'VERSION_MISMATCH: the zella_checkin_retry trigger has changed since zella_checkins_one_per_visit';
    end if;
  end if;
end $$;
create or replace function public.zella_checkin_retry_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.appointment_id is null or new.customer_id is null then return new; end if;
  if not (new.kind in ('feedback_request', 'post_appointment_follow_up', 'service_completed')
          or (new.kind = 'record_status_update' and coalesce(new.vars ->> 'record_title', '') = 'your visit' and not coalesce((new.vars ->> 'review')::boolean, false))) then
    return new;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_checkin:' || new.business_id::text || ':' || new.customer_id::text, 0));
  if exists (select 1 from public.followup_tasks f
              where f.business_id = new.business_id and f.customer_id = new.customer_id and f.appointment_id = new.appointment_id
                and f.id <> new.id and f.status in ('pending', 'in_progress', 'done')
                and (f.kind in ('feedback_request', 'post_appointment_follow_up', 'service_completed')
                     or (f.kind = 'record_status_update' and coalesce(f.vars ->> 'record_title', '') = 'your visit' and not coalesce((f.vars ->> 'review')::boolean, false)))) then
    raise exception 'NOT_RETRYABLE: They already had a check in after their visit.';
  end if;
  return new;
end $$;
revoke all on function public.zella_checkin_retry_trg() from public, anon, authenticated;
drop trigger if exists zella_checkin_retry on public.followup_tasks;
create trigger zella_checkin_retry before update of status on public.followup_tasks
  for each row when (old.status = 'failed' and new.status = 'pending') execute function public.zella_checkin_retry_trg();
commit;
