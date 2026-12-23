-- Zella Voice: at most one after-visit check-in per visit, for every business (owner decision PL7, 5 Dec 2026, D-104;
-- COM-4: "one after-visit check-in per visit", a ceiling no plan or business setting raises; AUT-4; DB-3; DB-5).
-- WHY: docs/admin/PLAN_LIMITS_AUDIT.md section 3.3 and section 4 row 3. A business could save after_visit = 'all'
-- (zella_message_courtesy.sql), which sent every after-visit check-in. And with 'one', the check counted one check-in
-- per customer inside check_in_hours (12 to 168), so a visit's feedback request and its post-visit follow-up 72 hours
-- later both went when the window was shorter: two check-ins for one visit.
-- WHAT CHANGES (seven functions, by exact text replacement, each guarded by md5; one new trigger, two new server-only
-- helpers and one new column):
--   zella_set_message_policy  after_visit accepts only 'one'; 'all' is refused with BAD_POLICY: after_visit (the
--                             choice that allows more is removed; no screen offers it today).
--   zella_message_policy_for  the business's policy always reads after_visit = 'one' (the ceiling is applied last, so
--                             a saved 'all' or an industry default can't raise it); the app's read shows what happens.
--   zella_message_policy_trg  a check-in is held back (skipped, outcome 'policy', the same reason as before) when the
--                             same visit (appointment) already had one, pending, in progress or done, at any time; the
--                             per customer window (check_in_hours) still applies on top. A check-in whose text may have
--                             gone ('unknown', sql/zella_text_unknown.sql, #950) counts as one. Production's version or
--                             that file's: both end as the same function, so that file goes first (it refuses after this one). It no longer reads
--                             after_visit, so no saved value can turn the rule off. It first takes a lock per
--                             customer (pg_advisory_xact_lock), so two check-ins written at the same moment are
--                             decided one after the other and the second sees the first (DB-8).
--   zella_industry_act        an industry "after a visit" automation's check-in (record_status_update, "your visit")
--                             is queued with the visit it is about (appointment_id), when the automation's entity is
--                             a booking of the same customer in the same business (TEN-5); before, it had none, so a later check-in for
--                             that visit passed once the window ended (CodeAnt P1 on #285). Other automations are
--                             unchanged (their entity is a record, never a booking).
--   zella_decide_draft        the same automation in draft mode: the approved draft is queued with that visit and the
--                             same "your visit" title, so it counts as the visit's check-in (CodeAnt P1 on #285); a
--                             draft whose text carries the business's review link is marked review, as the automation
--                             marks it outside draft mode, so it stays a review request, never a check-in (CodeAnt P2).
--                             This holds for any approved draft, a visit's or not: a draft about something else (an
--                             order, a record) whose text carries the review link is now a review request too, so
--                             while the business has review requests off it is skipped when approved ('Review
--                             requests are off for this business.'), as the automation's own message is; before this
--                             file it went as a plain status update whatever review_request said. It reads the draft's
--                             own mark first (message_drafts.review_request, below), so a link changed or removed while
--                             the draft waits keeps it a review request (CodeAnt on #285); the text check for the current
--                             link is only for a draft made before this file.
--   zella_industry_act, too:  a draft made from a message with {review_link} is marked review_request.
--   zella_record_status_touches_trg  a work order's or job's "service completed" check-in is queued with the booking
--                             linked to it (appointments.record_id: the latest one that has started, else the next one),
--                             so a later check-in for that booking is held back after check_in_hours too (CodeAnt on #285).
--   zella_admin_message_retry_check  Zella Voice's admin retry check says no ('They already had a check in after their
--                             visit.') when the retry trigger would refuse, so the Messaging page doesn't offer it (CodeAnt
--                             on #285). Production's version or sql/zella_brand_name_full.sql's, each paired with its result.
--   zella_is_visit_checkin, zella_checkin_visit_taken (new, server only): one rule for the trigger and the retry check.
--   message_drafts.review_request (new, empty boolean; NULL on drafts made before this file; recorded as made by this
--                             file, so the rollback drops it only then, and the drafts' marks go with it).
--   zella_checkin_retry (new trigger, BEFORE UPDATE of status on followup_tasks, failed to pending): a retried check-in
--                             whose visit had another check-in since is refused (NOT_RETRYABLE, nothing changes).
--                             A trigger or function of that name that differs from this file's is refused
--                             (VERSION_MISMATCH), never replaced; the trigger is checked whether or not the function
--                             is there (CodeAnt P2).
-- QUEUED BEFORE: a check-in already pending with no visit, or beside another check-in for its visit, stops the file
--   (CHECKINS_QUEUED; the old rule checked it only when it was written). Only the run that changes the rule checks it.
-- DATA: none rewritten (DB-5). A business that saved 'all' keeps that value in businesses.setup_data.message_policy;
--   it no longer has any effect. The read only count is in docs/admin/DEPLOY_ORDER.md ("Check-ins: at most 1 per visit").
-- WHO CAN DO WHAT AFTER: unchanged. Owners and admins of the business change its message policy (without 'all');
--   members read it; the trigger runs for every path that queues a customer message.
-- VERSION GUARD (DB-3): each function must be production's version (md5 of pg_get_functiondef below: from
--   sql/zella_message_courtesy.sql, the trigger's reason as sql/zella_writing_cleanup.sql words it)
--   or already this file's, else VERSION_MISMATCH and nothing changes. The production versions are kept in
--   zella_function_archive for the rollback; a re-run checks each archive row is production's version, whole (stored
--   md5 and text md5). Safe to run twice (DB-2).
-- VERIFY: select oid::regprocedure, md5(pg_get_functiondef(oid)) from pg_proc where proname in
--   ('zella_set_message_policy', 'zella_message_policy_for', 'zella_message_policy_trg', 'zella_industry_act',
--   'zella_decide_draft', 'zella_record_status_touches_trg', 'zella_admin_message_retry_check', 'zella_checkin_retry_trg',
--   'zella_is_visit_checkin', 'zella_checkin_visit_taken');
--   expected after it: zella_set_message_policy 40f96c7d75ab54dfadfbe4fa12adad40, zella_message_policy_for
--   7d18a3a1bf6afe61bb55a30cf6adcffa, zella_message_policy_trg f66667ed375a76652fe3862a74743249,
--   zella_industry_act f74dc27f2fdfa7d8146e5cac9df31361, zella_decide_draft fbc5e5cb88180e385d982e66936af8b4,
--   zella_record_status_touches_trg 35265294d5198af3f620da3d8eda38b9, zella_admin_message_retry_check 32cfeadf6bb5e98e1ae4cfdd8269a524 (f3f534eaecb1e36985c93e7376727bd6 after
--   sql/zella_brand_name_full.sql), zella_checkin_retry_trg bf88bef20726165bdf01856401d3052c, zella_is_visit_checkin f54d469fc3f541544cbbf7ba253c372c,
--   zella_checkin_visit_taken 9c663a793444509e0030e583488d92e6; and message_drafts.review_request exists.
-- TESTS: tests/checkins_one_per_visit/run.sh. ROLLBACK: sql/rollback/zella_checkins_one_per_visit_rollback.sql.
-- LOCKS: share row exclusive on followup_tasks until commit, waiting at most 2 seconds for it (lock_timeout); the
--   retry trigger is made with CREATE OR REPLACE TRIGGER under that same lock, never access exclusive, so a re-run
--   never waits behind a reader. The CHECKINS_QUEUED scan under it stops after 2 seconds (statement_timeout).
-- ORDER: after sql/zella_brand_name_full.sql when that file is applied at all (it refuses after this one, and its rollback
--   refuses while this file is applied).
-- Needs the owner's approval before it is applied to production (NN-4). Changes what customers receive once texting is
-- live: fewer check-in texts, and no review-link draft while review requests are off; never more.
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
  c_unknown constant text := '2674d2f58c42e96a38b9cae86f45e92a';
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
    ('public.zella_message_policy_trg()', '9ac287b6881bfee997e0fd97eef428dc', 'f66667ed375a76652fe3862a74743249',
     $o$elsif v_checkin and p ->> 'after_visit' = 'one' and exists (
          select 1 from public.followup_tasks f
           where f.customer_id = new.customer_id and f.business_id = new.business_id and f.status in ('pending', 'in_progress', 'done')
             and f.created_at > now() - make_interval(hours => greatest(12, least(168, coalesce((p ->> 'check_in_hours')::int, 36))))$o$,
     $n$elsif v_checkin and exists (   /* zella_checkins_one_per_visit: one per visit (COM-4), whatever the saved setting */
          select 1 from public.followup_tasks f
           where f.customer_id = new.customer_id and f.business_id = new.business_id and f.status in ('pending', 'in_progress', 'done', 'unknown')
             and (f.created_at > now() - make_interval(hours => greatest(12, least(168, coalesce((p ->> 'check_in_hours')::int, 36))))
                  or (new.appointment_id is not null and f.appointment_id = new.appointment_id))$n$,
     $o$  if new.kind = 'welcome_new_customer' and p ->> 'welcome' = 'off' then$o$,
     $n$  if v_checkin then   /* zella_checkins_one_per_visit (DB-8): one customer's check-ins are decided one at a time */
    perform pg_advisory_xact_lock(hashtextextended('zella_checkin:' || new.business_id::text || ':' || new.customer_id::text, 0));
  end if;
  if new.kind = 'welcome_new_customer' and p ->> 'welcome' = 'off' then$n$),
    ('public.zella_industry_act(uuid,jsonb,uuid,uuid,text,text,uuid)', '3c9078e8cad42cc952a9c94c96868b81', 'f74dc27f2fdfa7d8146e5cac9df31361',
     $o$make_interval(mins => greatest(1, coalesce((p_rule ->> 'delay_minutes')::int, 1))), null, interval '0');$o$,
     $n$make_interval(mins => greatest(1, coalesce((p_rule ->> 'delay_minutes')::int, 1))),
          (select ap.id from public.appointments ap where ap.id = p_entity and ap.business_id = p_biz and ap.customer_id = p_cust),   /* zella_checkins_one_per_visit: the visit, when the entity is this customer's booking in this business (COM-4, TEN-5) */
          interval '0');$n$,
     $o$insert into public.message_drafts (business_id, customer_id, body, reason, entity_id)
          values (p_biz, p_cust, v_line, left(coalesce(nullif(p_title, ''), 'Follow-up'), 120), p_entity);$o$,
     $n$insert into public.message_drafts (business_id, customer_id, body, reason, entity_id, review_request)
          values (p_biz, p_cust, v_line, left(coalesce(nullif(p_title, ''), 'Follow-up'), 120), p_entity,
                  v_link is not null);   /* zella_checkins_one_per_visit (CodeAnt on #285): it asks for a review, whatever the link becomes */$n$),
    ('public.zella_decide_draft(uuid,boolean,text)', '7b92fc3ca810755ab48ffe626cbaf2e2', 'fbc5e5cb88180e385d982e66936af8b4',
     $o$declare d public.message_drafts; v_body text; v_id uuid;$o$,
     $n$declare d public.message_drafts; v_body text; v_id uuid; v_visit uuid; v_review boolean;$n$,
     $o$    v_id := public.zella_queue_customer_message(d.business_id, d.customer_id, 'record_status_update',
              jsonb_build_object('status_line', v_body, 'status', 'draft', 'record_title', ''), interval '0', null, interval '0');
$o$,
     $n$    -- zella_checkins_one_per_visit (COM-4): an after-visit draft, whose entity is this customer's booking, is that visit's check-in
    v_visit := (select ap.id from public.appointments ap where ap.id = d.entity_id and ap.business_id = d.business_id and ap.customer_id = d.customer_id);
    -- a draft that asks for a review stays a review request, as the automation marks it when it isn't a draft (its text
    -- carries the business's review link, which is how the automation's {review_link} is written): never a check-in
    -- (CodeAnt on #285) the draft's own mark when the automation made it so (review_request); the link check is only for
    -- a draft made before zella_checkins_one_per_visit, which has no mark
    v_review := coalesce(d.review_request, (select position(b.setup_data ->> 'review_link' in v_body) > 0 from public.businesses b
                           where b.id = d.business_id and nullif(b.setup_data ->> 'review_link', '') is not null), false);
    v_id := public.zella_queue_customer_message(d.business_id, d.customer_id, 'record_status_update',
              jsonb_build_object('status_line', v_body, 'status', 'draft', 'record_title', case when v_visit is not null then 'your visit' else '' end, 'review', v_review), interval '0', v_visit, interval '0');
$n$),
    ('public.zella_record_status_touches_trg()', '2472798d91f5140634ae69388b8a1153', '35265294d5198af3f620da3d8eda38b9',
     $o$jsonb_build_object('record_title', new.title), interval '5 minutes', null, interval '1 day');$o$,
     $n$jsonb_build_object('record_title', new.title), interval '5 minutes',
        -- zella_checkins_one_per_visit (CodeAnt on #285): the visit is the booking for this work order or job
        -- (appointments.record_id), the latest one that has started, else the next one; none when it has no booking
        (select ap.id from public.appointments ap where ap.record_id = new.id and ap.business_id = new.business_id
            and ap.customer_id = new.customer_id and ap.status not in ('cancelled', 'no_show')
          order by (ap.start_time <= now()) desc, case when ap.start_time <= now() then ap.start_time end desc, ap.start_time limit 1),
        interval '1 day');$n$,
     null, null)
  ) v(sig, source_md5, target_md5, old_text, new_text, old_text2, new_text2)
  loop
    if to_regprocedure(r.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', r.sig; end if;
    d := pg_get_functiondef(r.sig::regprocedure);
    -- sql/zella_text_unknown.sql's version of the policy trigger (#950; it already counts 'unknown') gives the same result
    if r.sig = 'public.zella_message_policy_trg()' and (md5(d) = c_unknown or (md5(d) = r.target_md5 and exists (select 1
         from public.zella_function_archive a where a.migration = 'zella_checkins_one_per_visit' and a.signature = r.sig and a.definition_md5 = c_unknown))) then
      r.source_md5 := c_unknown; r.old_text := replace(r.old_text, $q$'done')$q$, $q$'done', 'unknown')$q$);
    end if;
    if md5(d) = r.target_md5 then
      -- a re-run: the archived original must be the paired one, whole (its stored md5 and the md5 of its text both
      -- production's), or the rollback could not put it back
      if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_checkins_one_per_visit' and a.signature = r.sig
                       and a.definition_md5 = r.source_md5 and md5(a.definition) = r.source_md5) then
        raise exception 'VERSION_MISMATCH: % is this file''s version but its archived original is missing or changed', r.sig;
      end if;
      continue;
    end if;
    n := replace(d, r.old_text, r.new_text);
    if r.old_text2 is not null then n := replace(n, r.old_text2, r.new_text2); end if;
    if md5(d) <> r.source_md5 or md5(n) <> r.target_md5 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', r.sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_checkins_one_per_visit', r.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_checkins_one_per_visit' and a.signature = r.sig
                     and a.definition_md5 = r.source_md5 and md5(a.definition) = r.source_md5) then
      raise exception 'VERSION_MISMATCH: the archive already holds another version of %', r.sig;
    end if;
    execute n;
    perform set_config('zella_checkins_one_per_visit.changed', 'on', true);   -- this run changes the rule (until commit)
  end loop;
end $$;
-- Check-ins already queued (pending) before this file were checked by the old rule only when they were written, and
-- nothing checks them again when they are sent (CodeAnt P2 on #285): one with no visit (an industry automation's, which
-- had none before this file) can never be tied to its visit, and one whose visit already has another check-in would go
-- as a second. While any such check-in is pending the file refuses (CHECKINS_QUEUED; nothing changes): apply it once
-- they have gone or a person has ended them (docs/admin/DEPLOY_ORDER.md, "Check-ins: at most 1 per visit"). The table is locked
-- against writes (reads go on) until this file commits, so no check-in is queued under the old rule in between. Only
-- the run that changes the rule checks this; a re-run, with this file's rule already in force, never waits.
-- The lock waits at most 2 seconds, as the other voice path files (backend review of #285): it conflicts with every
-- write to followup_tasks, which the appointment triggers make for the AI receptionist's bookings (AI-12), so a long
-- wait behind a busy transaction would hold those bookings up. Past 2 seconds the file stops (lock timeout), changes
-- nothing, and is run again later.
set local lock_timeout = '2s';
lock table public.followup_tasks in share row exclusive mode;
-- a draft's own mark that it asks for a review (CodeAnt nitpicks on #285): zella_industry_act sets it when it makes a
-- draft from a message with {review_link}; zella_decide_draft reads it, so a link changed or removed while the draft
-- waits never turns a review request into a plain update. NULL on drafts made before this file (zella_decide_draft
-- then checks the text for the current link, as before). A new, empty column (DB-6); same 2 second lock wait (AI-12).
-- Recorded when this file creates it, so the rollback drops only the column this file made (review of bb880ca0, as
-- sql/zella_sms_stop_line.sql records its key); a boolean one already there is used and kept; another type stops the
-- file (VERSION_MISMATCH), changing nothing
do $$
declare v_type text := (select format_type(a.atttypid, a.atttypmod) from pg_attribute a
                         where a.attrelid = 'public.message_drafts'::regclass and a.attname = 'review_request' and not a.attisdropped);
begin
  if v_type is null then
    alter table public.message_drafts add column review_request boolean;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_checkins_one_per_visit', 'created: column message_drafts.review_request', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  elsif v_type <> 'boolean' then
    raise exception 'VERSION_MISMATCH: message_drafts.review_request exists and is %, not boolean', v_type;
  end if;
end $$;
-- the scan runs while writes to followup_tasks wait, so it has a time limit of its own (backend review of #285): past 2
-- seconds the file stops and changes nothing
set local statement_timeout = '2s';
do $$ begin
  if coalesce(current_setting('zella_checkins_one_per_visit.changed', true), '') = 'on' and exists (select 1 from public.followup_tasks t
              where t.status = 'pending' and t.customer_id is not null
                and (t.kind in ('feedback_request', 'post_appointment_follow_up', 'service_completed')
                     or (t.kind = 'record_status_update' and coalesce(t.vars ->> 'record_title', '') = 'your visit' and not coalesce((t.vars ->> 'review')::boolean, false)))
                and (t.appointment_id is null
                     or exists (select 1 from public.followup_tasks f
                                 where f.business_id = t.business_id and f.customer_id = t.customer_id and f.appointment_id = t.appointment_id
                                   and f.id <> t.id and f.status in ('pending', 'in_progress', 'done', 'unknown')
                                   and (f.kind in ('feedback_request', 'post_appointment_follow_up', 'service_completed')
                                        or (f.kind = 'record_status_update' and coalesce(f.vars ->> 'record_title', '') = 'your visit' and not coalesce((f.vars ->> 'review')::boolean, false)))))) then
    raise exception 'CHECKINS_QUEUED: a check-in queued before this file is pending with no visit, or beside another check-in for its visit; apply this file once it has gone or a person has ended it (nothing changed)';
  end if;
end $$;
set local statement_timeout to default;
-- One rule for "this visit already had its check-in" (ARC-7), used by the retry trigger below and by Zella Voice's admin
-- retry check (CodeAnt nitpick on #285): zella_is_visit_checkin (a task is an after-visit check-in) and
-- zella_checkin_visit_taken (another check-in for the visit, pending, in progress or done). Server only. A function of
-- either name that isn't this file's is refused (VERSION_MISMATCH), never replaced
do $$ begin
  if (to_regprocedure('public.zella_is_visit_checkin(text,jsonb)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_is_visit_checkin(text,jsonb)'))) <> 'f54d469fc3f541544cbbf7ba253c372c')
     or (to_regprocedure('public.zella_checkin_visit_taken(uuid,uuid,uuid,uuid)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_checkin_visit_taken(uuid,uuid,uuid,uuid)'))) <> '9c663a793444509e0030e583488d92e6') then
    raise exception 'VERSION_MISMATCH: zella_is_visit_checkin or zella_checkin_visit_taken exists and is not this file''s version';
  end if;
end $$;
create or replace function public.zella_is_visit_checkin(p_kind text, p_vars jsonb) returns boolean
language sql immutable set search_path = '' as $f$
  select p_kind in ('feedback_request', 'post_appointment_follow_up', 'service_completed')
      or (p_kind = 'record_status_update' and coalesce(p_vars ->> 'record_title', '') = 'your visit' and not coalesce((p_vars ->> 'review')::boolean, false))
$f$;
create or replace function public.zella_checkin_visit_taken(p_business uuid, p_customer uuid, p_appointment uuid, p_task uuid) returns boolean
language sql stable set search_path = '' as $f$
  select exists (select 1 from public.followup_tasks f
                  where f.business_id = p_business and f.customer_id = p_customer and f.appointment_id = p_appointment
                    and f.id <> p_task and f.status in ('pending', 'in_progress', 'done', 'unknown') and public.zella_is_visit_checkin(f.kind, f.vars))
$f$;
revoke all on function public.zella_is_visit_checkin(text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.zella_checkin_visit_taken(uuid, uuid, uuid, uuid) from public, anon, authenticated, service_role;
-- Zella Voice's admin retry check (zella_admin_message_retry_check, which the Messaging page reads to offer Retry) says
-- no for a failed check-in whose visit had another check-in since, in the trigger's words, so the screen doesn't offer
-- a retry the trigger then refuses (CodeAnt nitpick on #285). One exact text edit, on production's version (3d1d6c38)
-- or on sql/zella_brand_name_full.sql's (1c965468, earlier in the deploy order), each paired with its result; anything
-- else VERSION_MISMATCH. Original archived for the rollback
do $$
declare
  s constant text := 'public.zella_admin_message_retry_check(text,uuid)';
  pairs constant jsonb := jsonb_build_object('3d1d6c387b073960130a38f48c49aa31', '32cfeadf6bb5e98e1ae4cfdd8269a524', '1c96546827e051508638022a1a65234c', 'f3f534eaecb1e36985c93e7376727bd6');
  o constant text := $o$    return jsonb_build_object('ok', true, 'source', 'follow_up', 'source_id', task.id, 'attempts', task.attempts);$o$;
  n constant text := $n$    if task.appointment_id is not null and task.customer_id is not null and public.zella_is_visit_checkin(task.kind, task.vars)
       and public.zella_checkin_visit_taken(task.business_id, task.customer_id, task.appointment_id, task.id) then   /* zella_checkins_one_per_visit (CodeAnt on #285) */
      return jsonb_build_object('ok', false, 'why', 'They already had a check in after their visit.');
    end if;
    return jsonb_build_object('ok', true, 'source', 'follow_up', 'source_id', task.id, 'attempts', task.attempts);$n$;
  d text; v_new text;
begin
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  if exists (select 1 from jsonb_each_text(pairs) p where p.value = md5(d)) then
    -- a re-run: the archived original must be the one paired with this result, whole
    if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_checkins_one_per_visit' and a.signature = s
                     and md5(a.definition) = a.definition_md5 and pairs ->> a.definition_md5 = md5(d)) then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its archived original is missing or changed', s;
    end if;
    return;
  end if;
  if not pairs ? md5(d) or (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
  end if;
  v_new := replace(d, o, n);
  if md5(v_new) <> pairs ->> md5(d) then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version', s; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_checkins_one_per_visit', s, d, md5(d)) on conflict (migration, signature) do nothing;
  if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_checkins_one_per_visit' and a.signature = s
                   and a.definition_md5 = md5(d) and md5(a.definition) = md5(d)) then
    raise exception 'VERSION_MISMATCH: the archive already holds another version of %', s;
  end if;
  execute v_new;
end $$;
-- A failed check-in put back to pending (zella_admin_message_retry) passes no insert trigger, so it is checked here: when
-- its visit has had another check-in since (pending, in progress or done), the retry is refused and nothing changes
-- (CodeAnt P1 on #285). The same customer lock as the insert path, so the two are decided one at a time.
do $$
declare f regprocedure := to_regprocedure('public.zella_checkin_retry_trg()');
  -- the retry trigger as this file creates it, and that it is on (tgenabled O)
  want_trigger constant text := 'CREATE TRIGGER zella_checkin_retry BEFORE UPDATE OF status ON public.followup_tasks FOR EACH ROW WHEN (((old.status = ''failed''::text) AND (new.status = ''pending''::text))) EXECUTE FUNCTION zella_checkin_retry_trg()|O';
begin
  if f is not null and md5(pg_get_functiondef(f)) <> 'bf88bef20726165bdf01856401d3052c' then
    raise exception 'VERSION_MISMATCH: zella_checkin_retry_trg exists and is not this file''s version';
  end if;
  -- the trigger too (CodeAnt P2 on #285), checked whether or not the function is there: a trigger of that name on
  -- followup_tasks is replaced only when it is exactly this file's (so it calls this file's function) and switched on,
  -- and this file's function is attached nowhere else
  if coalesce((select replace(pg_get_triggerdef(t.oid), 'EXECUTE FUNCTION public.', 'EXECUTE FUNCTION ') || '|' || t.tgenabled::text
                 from pg_trigger t where t.tgrelid = 'public.followup_tasks'::regclass and t.tgname = 'zella_checkin_retry'),
              want_trigger) <> want_trigger
     or (f is not null and exists (select 1 from pg_trigger t where t.tgfoid = f and not (t.tgrelid = 'public.followup_tasks'::regclass and t.tgname = 'zella_checkin_retry'))) then
    raise exception 'VERSION_MISMATCH: the zella_checkin_retry trigger has changed since zella_checkins_one_per_visit';
  end if;
end $$;
create or replace function public.zella_checkin_retry_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.appointment_id is null or new.customer_id is null or not public.zella_is_visit_checkin(new.kind, new.vars) then
    return new;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_checkin:' || new.business_id::text || ':' || new.customer_id::text, 0));
  if public.zella_checkin_visit_taken(new.business_id, new.customer_id, new.appointment_id, new.id) then
    raise exception 'NOT_RETRYABLE: They already had a check in after their visit.';
  end if;
  return new;
end $$;
revoke all on function public.zella_checkin_retry_trg() from public, anon, authenticated;
-- CREATE OR REPLACE TRIGGER takes share row exclusive, the lock this file already holds; a drop and create took access
-- exclusive on a re-run, which waits for every reader (backend review of #285)
create or replace trigger zella_checkin_retry before update of status on public.followup_tasks
  for each row when (old.status = 'failed' and new.status = 'pending') execute function public.zella_checkin_retry_trg();
commit;
