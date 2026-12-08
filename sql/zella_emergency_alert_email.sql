-- Zella Voice: an emergency reaches the business's owners and admins by email from Zella Voice, always, with the call
-- it is about and the time on the business's clock (owner decisions, 4 Dec 2026; DB-10, PRV-3, COM-5, UX-2).
-- NEEDS sql/zella_tool_policy_shared.sql (pull request #235) FIRST: zella_ai_voice must be #235's version (md5
-- d1b0fa83bce646e586692ad4d95a442b). If #235 changes, recompute the guard and the patched md5 below.
-- Purpose:
--   Today an emergency already makes an urgent notification that is emailed (N1, "A caller needs a person now") to the
--   owners and admins through the platform outbox (sql/zella_email_delivery.sql), keyed per notification and person and
--   recorded as a dry run while email_live is off. Missing: which call, when, and the email could be turned off.
--   1. zella_ai_voice (#235's version, patched by checked exact text): the emergency notification names its call
--      (staff_notifications.entity_id = the call), through zella_notify instead of zella_notify_owners. Nothing else.
--   2. zella_emergency_email_facts(business, call, at, notification, person) (server only): the call id only when that call belongs to the
--      business (TEN-5), and the time in American style on the business's clock with the zone named
--      ("Dec 4, 2026 at 8:05 AM, Chicago time", AA21, AA27; DB-10). Calls carry no location yet, so the business's time
--      zone is the one (an unknown zone falls back to America/New_York). No caller details (PRV-3, COM-5). And which
--      email to write (email_code): N2, or N1 when an earlier worker already queued that person's copy as N1.
--   3. zella_claim_notification_emails (patched by checked exact text, production's version or the one of
--      sql/zella_business_clock.sql, built, not applied): an emergency is always emailed to the owners and admins, a
--      notification preference never stops it (owner, 4 Dec 2026); other notifications keep their preferences. An
--      emergency's item also carries call_id, reported_at and email_code. The platform-emails worker writes it as
--      email N2 ("Emergency reported on a call at <time>. Open the CRM to see it.", button "Open the call"), mandatory,
--      keyed email:N2:<notification>:<person>, so a retry never queues twice; while email_live is off it is a dry run.
--      Every version pair still emails (CodeRabbit, #248): the worker writes N1 under N1's key whenever the claim
--      doesn't name N2 with its time (the claim before this file: the worker deployed first, or this file rolled
--      back), and the claim names N1 when that person's N1 copy is already queued (the cutover sends no second copy).
--   4. zella_call_alert_email(call) (members of the call's business): the real outbox state of that call's emergency
--      emails (N1 or N2 copies), counts by state, the number of people and the last sent time, for the CRM call view. No addresses, no
--      names, no caller details. Not a member: NOT_ALLOWED.
-- Not changed: the outbox, the live switch, the n8n workflows, texts (an emergency is never texted: pull request #246).
-- Order: apply after #235's file. If sql/zella_business_clock.sql is applied later, its guard refuses this file's
--   claim (VERSION_MISMATCH); apply it before this file, or roll this back first.
-- Who can do what after it: members of a business read their own calls' alert state; everything else is server only.
-- Version guard (DB-3): every replaced function must be a version this file was written against or this file's own,
--   else VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2). Exact pairs, each result checked after the
--   edit. Owner decision D-258 (7 Dec 2026): production has #678 and #725, so zella_ai_voice may also be #235's with them
--   (45d405b3); it becomes 84dc18a8, exactly what #678 and #725 make of this file's own version (#725's list). #678's,
--   #725's and #235's rollbacks refuse while this file sits on top.
-- Verify: tests/emergency_alert_email/run.sh. Rollback: sql/rollback/zella_emergency_alert_email_rollback.sql (exact).
-- Needs the owner's approval before production (NN-4). Nothing is sent by this file.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));


-- the facts an emergency email needs: the call (only one of this business), when, on the business's clock, and which
-- email to write: N2, unless an earlier worker already queued this person's copy as N1 (then N1 under its key, so the
-- cutover never sends a second copy)
create or replace function public.zella_emergency_email_facts(p_business uuid, p_call uuid, p_at timestamptz, p_note uuid, p_user uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text; v_call uuid;
begin
  select coalesce(nullif(trim(b.timezone), ''), 'America/New_York') into v_tz from public.businesses b where b.id = p_business;
  if v_tz is null or not exists (select 1 from pg_timezone_names where name = v_tz) then v_tz := 'America/New_York'; end if;
  select c.id into v_call from public.calls c where c.id = p_call and c.business_id = p_business;
  return jsonb_build_object('call_id', v_call,
    'reported_at', to_char(coalesce(p_at, now()) at time zone v_tz, 'Mon FMDD, YYYY "at" FMHH12:MI AM') || ', '
                   || replace(regexp_replace(v_tz, '^.*/', ''), '_', ' ') || ' time',
    'email_code', case when exists (select 1 from public.platform_emails e where e.business_id = p_business
                                     and e.dedupe_key = 'email:N1:' || p_note || ':' || p_user) then 'N1' else 'N2' end);
end $$;
revoke all on function public.zella_emergency_email_facts(uuid, uuid, timestamptz, uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_emergency_email_facts(uuid, uuid, timestamptz, uuid, uuid) to service_role;

-- the CRM call view: the real state of that call's emergency emails (UX-2), for members of the call's business only
create or replace function public.zella_call_alert_email(p_call_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_biz uuid; v_notes uuid[]; v_counts jsonb; v_people integer; v_last timestamptz; v_waiting integer;
begin
  select c.business_id into v_biz from public.calls c where c.id = p_call_id;
  if auth.uid() is null or v_biz is null or not exists (select 1 from public.business_members m
       where m.business_id = v_biz and m.user_id = auth.uid() and m.status = 'active') then
    raise exception 'NOT_ALLOWED';
  end if;
  select coalesce(array_agg(s.id), '{}') into v_notes from public.staff_notifications s
   where s.business_id = v_biz and s.kind = 'emergency_call' and s.entity_id = p_call_id;
  if cardinality(v_notes) = 0 then return jsonb_build_object('alerted', false); end if;
  -- notifications not yet handed to the outbox
  select count(*) into v_waiting from public.staff_notifications s where s.id = any (v_notes) and s.delivery_status in ('pending', 'sending');
  select jsonb_build_object('queued', count(*) filter (where e.status in ('queued', 'sending')), 'sent', count(*) filter (where e.status = 'sent'),
                            'dry_run', count(*) filter (where e.status = 'dry_run'), 'failed', count(*) filter (where e.status in ('failed', 'held')),
                            'suppressed', count(*) filter (where e.status = 'suppressed')),
         count(distinct e.user_id), max(e.sent_at)
    into v_counts, v_people, v_last
    from public.platform_emails e
   where e.business_id = v_biz and e.code in ('N1', 'N2') and e.dedupe_key ~ '^email:N[12]:'
     and split_part(e.dedupe_key, ':', 3) = any (select x::text from unnest(v_notes) x);
  return jsonb_build_object('alerted', true, 'waiting', v_waiting, 'people', v_people, 'emails', v_counts, 'last_sent_at', v_last);
end $$;
revoke all on function public.zella_call_alert_email(uuid) from public, anon;
grant execute on function public.zella_call_alert_email(uuid) to authenticated, service_role;

do $$
declare
  f record; d text; v_new text; k integer;
  -- (signature, versions written against, this file's versions, [old text, new text] pairs)
  v_voice_old constant text := $q$    perform public.zella_notify_owners(v_biz, 'emergency_call', 'Emergency call', left(coalesce(v_cname, 'A caller') || ': ' || v_msg, 300), 'urgent', 'calls');$q$;
  v_voice_new constant text := $q$    -- the notification names its call, so the emergency email links to it (zella_emergency_alert_email)
    perform public.zella_notify(v_biz, 'emergency_call', 'Emergency call', left(coalesce(v_cname, 'A caller') || ': ' || v_msg, 300), 'urgent', 'calls', v_call.id, null);$q$;
  v_pref_old constant text := $q$      if coalesce(v_pref, v_default) then$q$;
  v_pref_new constant text := $q$      -- an emergency is always emailed to the owners and admins: no preference stops it (owner, 4 Dec 2026)
      if n.kind = 'emergency_call' or coalesce(v_pref, v_default) then$q$;
  v_item_old constant text := $q$          'title', left(regexp_replace(n.title, '[\r\n]+', ' ', 'g'), 200), 'body', n.body));$q$;
  v_item_new constant text := $q$          'title', left(regexp_replace(n.title, '[\r\n]+', ' ', 'g'), 200), 'body', n.body)
          || case when n.kind = 'emergency_call' then public.zella_emergency_email_facts(n.business_id, n.entity_id, n.created_at, n.id, m.user_id) else '{}'::jsonb end);$q$;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_notify(uuid,text,text,text,text,text,uuid,uuid)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      -- exact pairs (owner decision D-258, 7 Dec 2026): #235's on production's before #678, or #235's with #678 and #725
      -- (production now, 45d405b3), which becomes exactly what #678 and #725 make of this file's own version (84dc18a8,
      -- the md5 #725 lists for it), so the caller match and the emergency's caller ID customer stay
      ('public.zella_ai_voice(text,uuid,text,jsonb)', array['d1b0fa83bce646e586692ad4d95a442b', '45d405b31af1e3115ab2bbabd7ca8296'],
       array['1e2176ba3a7f0d4f1b6fcadeba49e341', '84dc18a8196ec588cd2b9141eda69f60'], array[v_voice_old, v_voice_new]),
      ('public.zella_claim_notification_emails(integer)', array['3c9d72b6d43cb3e4fb44cc90d6c7714f', '6be0e9f364b62a9f1057c588d0cdd566'],
       array['664bb90d45239496daa337f69442cb4e', '63175688b3275ae6aeb5fa321e2915f4'], array[v_pref_old, v_pref_new, v_item_old, v_item_new])) t(sig, olds, mine, pairs) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_tool_policy_shared.sql first)', f.sig; end if;
    d := pg_get_functiondef(to_regprocedure(f.sig));
    if md5(d) = any (f.mine) then continue; end if;   -- already this file's version
    k := array_position(f.olds, md5(d));   -- exact pairs: the k-th version found becomes the k-th result
    if k is null then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (apply sql/zella_tool_policy_shared.sql first)', f.sig;
    end if;
    if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_emergency_alert_email' and a.signature = f.sig and a.definition_md5 <> md5(d)) then
      raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of % for this file; nothing changed', f.sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_emergency_alert_email', f.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    v_new := d;
    for i in 1 .. array_length(f.pairs, 1) by 2 loop
      if (length(v_new) - length(replace(v_new, f.pairs[i], ''))) / length(f.pairs[i]) <> 1 then
        raise exception 'VERSION_MISMATCH: % does not contain the expected text exactly once', f.sig;
      end if;
      v_new := replace(v_new, f.pairs[i], f.pairs[i + 1]);
    end loop;
    execute v_new;
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.mine[k] then
      raise exception 'VERSION_MISMATCH: % did not become this file''s version; nothing changed', f.sig;
    end if;
  end loop;
end $$;

commit;
