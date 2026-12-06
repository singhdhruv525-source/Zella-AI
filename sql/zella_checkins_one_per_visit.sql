-- Zella Voice: at most one after-visit check-in per visit, for every business (owner decision PL7, 5 Dec 2026, D-104;
-- COM-4: "one after-visit check-in per visit", a ceiling no plan or business setting raises; AUT-4; DB-3; DB-5).
-- WHY: docs/admin/PLAN_LIMITS_AUDIT.md section 3.3 and section 4 row 3. A business could save after_visit = 'all'
-- (zella_message_courtesy.sql), which sent every after-visit check-in. And with 'one', the check counted one check-in
-- per customer inside check_in_hours (12 to 168), so a visit's feedback request and its post-visit follow-up 72 hours
-- later both went when the window was shorter: two check-ins for one visit.
-- WHAT CHANGES (four functions, by exact text replacement, each guarded by md5):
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
     null, null)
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
commit;
