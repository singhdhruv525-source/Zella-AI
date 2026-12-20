-- Zella Voice: a reminder whose provider gave no answer is held as 'unknown', never retried blindly (ARC-4; CodeAnt on
-- #677, the coordinator's ruling of 6 Dec 2026).
-- WHY: when Telnyx gives no answer the text may have gone out. The SMS Sender held the reminder by not finishing it,
-- but zella_check_engine_health frees reminders stuck in 'sending' for over an hour back to 'pending', so a held reminder
-- was claimed again and finished as skipped (or, without the message log's dedupe, sent twice).
-- WHAT IT ADDS (expand only; one index is widened):
--   1. appointment_reminders.status accepts 'unknown' (appointment_reminders_status_check, production's list plus
--      'unknown'). The claim takes only 'pending' and the stuck-work sweep frees only 'sending', so an unknown reminder
--      stays as it is until a person resolves it (checks Telnyx, then marks it sent or cancelled). No screen for that yet
--      (it needs an approved mock-up, D-227).
--   2. zella_hold_reminder(reminder, business, claim token, reason): server only, with the work envelope's checks
--      (sql/zella_envelope_reminders.sql): another business's envelope is TENANT_MISMATCH (errcode 23514), a claim
--      that isn't the current one (or a reminder not in 'sending') is CLAIM_LOST and changes nothing. Otherwise the
--      reminder becomes 'unknown' with the reason, its claim is cleared (the token can never act on it again), and one
--      urgent platform alert (reminder_unknown, deduplicated per reminder) names the reminder, its booking and its
--      business, so staff find it. Answers 'unknown'.
--   3. zella_reminder_reconcile(reminder, sent, note): the way out of 'unknown' (ARC-4: reconciled with the provider).
--      A Zella Voice admin with comms.manage and two step sign in (NOT_ALLOWED, MFA_REQUIRED), only for an unknown
--      text reminder (NOT_UNKNOWN, CHANNEL_NOT_SUPPORTED). Sent: the reminder is sent (and its logged text message too). Not sent: the reminder is
--      cancelled (never offered for "Send again"), the lost attempt's text message log row failed, so a resend under the same key is queued
--      again as a real send, never a "duplicate" that would mark it sent with nothing going out (NN-11). Either way the
--      booking's reminders are then planned again for its current time (zella_replace_reminders, as for a moved
--      booking; COM-15 and the owner, 6 Dec 2026: never a missed reminder for the real booking time, never a wrong one):
--      a booking moved meanwhile gets its reminders for the new time, a cancelled or past one gets none, nothing extra
--      goes out for one that didn't move. "Not sent" with no other reminder of that kind pending, being sent or unknown: this
--      reminder goes out once rather than none at all, inside 07:00-21:00 in the recipient's zone (else at the next
--      07:00), never under an hour before the visit, and only when every template it could use names the date and
--      time without relative words (COM-3, COM-15, NN-11).
--      One audit row (reminder.reconciled) on the business: before and after, and only that a note was given (the
--      note's words stay out of a row every member reads, TEN-9).
--   4. zella_admin_messaging_overview: its "waiting" counts gain reminders_unknown (OBS-4), by exact text replacement
--      of production's version (md5 guarded, archived in zella_function_archive).
--   5. appointment_reminders_one_live_idx (one live reminder per booking, kind and hours) covers 'unknown' too, beside
--      'pending' and 'sending' (CodeAnt P2 on #677). The replans (zella_replace_reminders for a moved booking,
--      zella_resync_reminders for changed settings) insert with "on conflict do nothing" and cancel only pending rows,
--      so a replan now skips the slot an unknown reminder holds instead of adding a second reminder (another id and
--      dedupe key) that would be sent before anyone resolves the lost attempt (a time planned as 'skipped' is not
--      covered by the index: item 7 keeps that one out too); and "not sent" can always put the
--      reminder back to pending. Same name and columns; rebuilt in this transaction (no row can be unknown before this
--      file, so the build never refuses a row). It blocks reminder writes while it builds; the table is small.
--   6. zella_reminder_channel_stale and the claim: a reminder whose channel is no longer its automation's (the business
--      switched texts to email) is never sent, whichever path queued it (a retry, the stuck-work sweep, a reconcile):
--      the claim (zella_claim_reminders, one exact edit, archived first) skips it as channel_changed, unless its own
--      fallback explains it (the automation's channel can't reach the customer, the row's can) (CodeAnt P2 on #677).
--   7. zella_schedule_reminders (every replan plans through it: zella_replace_reminders, zella_resync_reminders by way of
--      zella_replan_reminders, and the reconcile): a time it records as 'skipped' (it can't land in its window) is never
--      written beside an unknown reminder for the same booking, kind and hours (the owner, 20 Dec 2026). One exact edit
--      of production's version (md5 guarded, archived in zella_function_archive); missing, nothing to edit (before
--      sql/zella_reminder_times.sql the replans write only pending rows, which item 5's index covers).
-- DEPENDS ON: sql/zella_envelope_reminders.sql (claim_token_hash); zella_platform_alert, zella_admin_can,
--   zella_mfa_satisfied, zella_function_archive (production).
-- VERSION GUARD (DB-3): the status constraint and the live index must be production's or this file's; the function absent or this file's
--   (md5). Otherwise VERSION_MISMATCH and nothing changes. Missing: the constraint, the live index or the messaging
--   overview is VERSION_MISMATCH ("missing", production has them); the two functions this file makes may be missing. Read committed only, under the schema change lock. Safe to run
--   twice (DB-2).
-- WHO CAN DO WHAT AFTER: only the service role (the SMS Sender) holds a reminder; only a Zella Voice admin with
--   comms.manage and two step sign in reconciles one; signed in business members and anon can do neither.
-- TESTS: tests/reminder_unknown/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_reminder_unknown_rollback.sql: refuses (UNKNOWN_REMINDERS) while any reminder is unknown
--   (a person resolves them first; nothing recorded is deleted, DB-4); otherwise drops the function and restores
--   production's constraint and live index exactly.
-- DEPLOY: database only, with the owner's approval (NN-4), before the SMS Sender workflow that calls it.
-- Rules: ARC-4, TEN-13, AUT-4, NN-11, DB-1 to DB-4, SEC-7.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  v_con text := (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.appointment_reminders'::regclass and conname = 'appointment_reminders_status_check');
  f regprocedure := to_regprocedure('public.zella_hold_reminder(uuid,uuid,text,text)');
begin
  if to_regclass('public.appointment_reminders') is null or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or not exists (select 1 from pg_attribute where attrelid = 'public.appointment_reminders'::regclass and attname = 'claim_token_hash' and not attisdropped) then
    raise exception 'VERSION_MISMATCH: apply sql/zella_envelope_reminders.sql first (appointment_reminders.claim_token_hash, zella_platform_alert)';
  end if;
  -- missing objects, each a deliberate answer (tenant review on #677): the constraint, the live index and the messaging
  -- overview this file changes must be there (production has them); missing is a state this file was not written for.
  -- zella_hold_reminder and zella_reminder_reconcile may be missing: this file makes them.
  if v_con is null then
    raise exception 'VERSION_MISMATCH: appointment_reminders_status_check is missing (production has it); nothing changed';
  end if;
  if to_regclass('public.appointment_reminders_one_live_idx') is null then
    raise exception 'VERSION_MISMATCH: appointment_reminders_one_live_idx is missing (production has it); nothing changed';
  end if;
  if to_regprocedure('public.zella_admin_messaging_overview(timestamptz,timestamptz)') is null then
    raise exception 'VERSION_MISMATCH: zella_admin_messaging_overview is missing (production has it); nothing changed';
  end if;
  if to_regprocedure('public.zella_claim_reminders(integer,text)') is null then
    raise exception 'VERSION_MISMATCH: zella_claim_reminders is missing (production has it); nothing changed';
  end if;
  if v_con is distinct from 'CHECK ((status = ANY (ARRAY[''pending''::text, ''sending''::text, ''sent''::text, ''failed''::text, ''cancelled''::text, ''skipped''::text])))'
     and v_con is distinct from 'CHECK ((status = ANY (ARRAY[''pending''::text, ''sending''::text, ''sent''::text, ''failed''::text, ''cancelled''::text, ''skipped''::text, ''unknown''::text])))' then
    raise exception 'VERSION_MISMATCH: appointment_reminders_status_check is not production''s or this file''s (%)', v_con;
  end if;
  if pg_get_indexdef(to_regclass('public.appointment_reminders_one_live_idx')) is distinct from
       $i$CREATE UNIQUE INDEX appointment_reminders_one_live_idx ON public.appointment_reminders USING btree (appointment_id, kind, COALESCE(hours_before, (0)::numeric)) WHERE (status = ANY (ARRAY['pending'::text, 'sending'::text]))$i$
     and pg_get_indexdef(to_regclass('public.appointment_reminders_one_live_idx')) is distinct from
       $i$CREATE UNIQUE INDEX appointment_reminders_one_live_idx ON public.appointment_reminders USING btree (appointment_id, kind, COALESCE(hours_before, (0)::numeric)) WHERE (status = ANY (ARRAY['pending'::text, 'sending'::text, 'unknown'::text]))$i$ then
    raise exception 'VERSION_MISMATCH: appointment_reminders_one_live_idx is not production''s or this file''s';
  end if;
  if f is not null and md5(pg_get_functiondef(f)) <> '4e79415c5342acb84ab4b112f45b7a6d' then
    raise exception 'VERSION_MISMATCH: a different zella_hold_reminder already exists';
  end if;
  if to_regprocedure('public.zella_reminder_reconcile(uuid,boolean,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_reminder_reconcile(uuid,boolean,text)'))) <> '87d1fed406bbe36449f643aa1652fef5' then
    raise exception 'VERSION_MISMATCH: a different zella_reminder_reconcile already exists';
  end if;
  if to_regprocedure('public.zella_reminder_channel_stale(uuid)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_reminder_channel_stale(uuid)'))) <> '8095280e7ac228c5bd82bc62aa09a3c1' then
    raise exception 'VERSION_MISMATCH: a different zella_reminder_channel_stale already exists';
  end if;
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_admin_can(text)') is null
     or to_regprocedure('public.zella_mfa_satisfied()') is null then
    raise exception 'VERSION_MISMATCH: zella_function_archive, zella_admin_can or zella_mfa_satisfied is missing';
  end if;
  if md5(pg_get_functiondef('public.zella_admin_messaging_overview(timestamptz,timestamptz)'::regprocedure))
       not in ('c845850aab5be0ca467bfb44a9a1eb76', 'b9f11dc598915131f450eaaa2fc7a02a') then
    raise exception 'VERSION_MISMATCH: zella_admin_messaging_overview is not production''s version or this file''s';
  end if;
end $$;

-- production's statuses plus 'unknown' (the check is widened: every existing row passes it)
alter table public.appointment_reminders drop constraint if exists appointment_reminders_status_check;
alter table public.appointment_reminders add constraint appointment_reminders_status_check
  check (status = any (array['pending', 'sending', 'sent', 'failed', 'cancelled', 'skipped', 'unknown']));
-- an unknown reminder keeps its slot: no replan adds a second reminder beside it (CodeAnt P2 on #677). Rebuilt only
-- from production's definition (the guard above refuses any other), so a second run changes nothing
do $$ begin
  if pg_get_indexdef(to_regclass('public.appointment_reminders_one_live_idx')) not like '%''unknown''%' then
    drop index public.appointment_reminders_one_live_idx;
    create unique index appointment_reminders_one_live_idx on public.appointment_reminders
      (appointment_id, kind, coalesce(hours_before, 0)) where status in ('pending', 'sending', 'unknown');
  end if;
end $$;

create or replace function public.zella_hold_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_reason text)
returns text language plpgsql security definer set search_path = public as $function$
declare r record;
begin
  select * into r from public.appointment_reminders where id = p_reminder_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if p_business_id is null or r.business_id <> p_business_id then
    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the reminder does not belong to the business in the envelope';
  end if;
  if r.status <> 'sending' or r.claim_token_hash is null or p_claim_token is null
     or r.claim_token_hash <> encode(sha256(convert_to(p_claim_token, 'UTF8')), 'hex') then
    return 'CLAIM_LOST';
  end if;
  update public.appointment_reminders set status = 'unknown', error = left(coalesce(p_reason, 'No answer from the provider.'), 300),
         claim_token_hash = null
   where id = p_reminder_id;
  perform public.zella_platform_alert('reminder_unknown', 'A reminder may or may not have been sent',
    'The provider gave no answer, so it may have gone out. It is held and will not be sent again: check the provider, then mark it sent or cancelled.',
    'urgent', r.business_id, 'reminder_unknown:' || r.id,
    jsonb_build_object('reminder_id', r.id, 'appointment_id', r.appointment_id, 'channel', r.channel, 'kind', r.kind));
  return 'unknown';
end $function$;
revoke all on function public.zella_hold_reminder(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.zella_hold_reminder(uuid, uuid, text, text) to service_role;

create or replace function public.zella_reminder_reconcile(p_reminder_id uuid, p_sent boolean, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $function$
declare r record; v_key text; a record; v_status text; v_tz text; v_local timestamp; v_due timestamptz; v_template text;
begin
  if auth.uid() is null or not public.zella_admin_can('comms.manage') then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_sent is null then raise exception 'INVALID_INPUT'; end if;
  select * into r from public.appointment_reminders where id = p_reminder_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if r.status <> 'unknown' then raise exception 'NOT_UNKNOWN: only a reminder whose sending is unknown is reconciled here'; end if;
  -- texts only: an email reminder's log is email_messages, and only the SMS Sender holds a reminder as unknown today
  if r.channel <> 'sms' then raise exception 'CHANNEL_NOT_SUPPORTED: only a text reminder is reconciled here'; end if;
  v_key := 'reminder:' || r.id;   -- the key the reminder's text message was logged under (sql/zella_envelope_reminders.sql)
  if p_sent then
    update public.appointment_reminders set status = 'sent', sent_at = now(), error = null where id = r.id;
    update public.sms_messages set status = 'sent', sent_at = coalesce(sent_at, now()), updated_at = now()
     where business_id = r.business_id and metadata ->> 'dedupe_key' = v_key and status = 'queued';
  else
    -- cancelled, not failed: nothing failed now, and "Send again" (zella_retry_failed, failed only) must never queue the
    -- old slot beside the current plan
    update public.appointment_reminders set status = 'cancelled', error = 'Not sent (checked with the provider); replaced by the current plan.' where id = r.id;
    -- the lost attempt's log row: failed, so a resend under the same key is queued again (zella_log_outbound_sms)
    update public.sms_messages set status = 'failed', updated_at = now(),
           metadata = metadata || jsonb_build_object('error', 'Not sent (checked with the provider).')
     where business_id = r.business_id and metadata ->> 'dedupe_key' = v_key and status = 'queued';
  end if;
  -- the booking may have moved, or been cancelled, while its reminder was unknown (no replan could take the slot it
  -- held): its reminders are planned again for its current time, the way a moved booking's are (COM-15; the owner, 6 Dec
  -- 2026: a customer never misses the reminder for their real booking time, nor gets a wrong one). Pending ones are
  -- replaced, slots still ahead are planned, a cancelled or past booking gets none.
  perform public.zella_replace_reminders(r.appointment_id, false, 'reconciled');
  -- "not sent", and no other reminder of this kind is pending, being sent or unknown (its slots are past): this reminder goes out
  -- once, rather than none at all (the owner, 6 Dec 2026), only as COM-3 and COM-15 allow and only with words that are
  -- true at any time:
  --   - inside 07:00-21:00 in the recipient's zone (zella_recipient_timezone when there, else the booking's, else the
  --     business's, else America/New_York): now; outside it: the next 07:00 there (it can't move earlier than now);
  --   - never under an hour before the visit, never past it;
  --   - only when every template it could be sent with (the business's resolved appointment template, each locale)
  --     names the date and the time ({{date}}, {{time}}) and no relative day or hours ("tomorrow", "in 24 hours"):
  --     sent at another time than its slot, a relative word would be wrong (NN-11, P2).
  select * into a from public.appointments where id = r.appointment_id;
  if not p_sent and found and a.status in ('scheduled', 'confirmed') and coalesce(a.booking_state, 'confirmed') = 'confirmed'
     -- never on a channel its automation no longer sends with (CodeAnt P2 on #677)
     and not public.zella_reminder_channel_stale(r.id)
     -- any other reminder of this kind still in flight counts, whatever its due time: pending (due, or planned ahead),
     -- sending (the replan cancels only pending ones, so one being sent stays) or unknown (it may have reached the
     -- customer). Either way the customer may get that text, so this one is not sent as well (CodeAnt P2 on #677)
     and not exists (select 1 from public.appointment_reminders x where x.appointment_id = r.appointment_id and x.kind = r.kind
                      and x.id <> r.id and x.status in ('pending', 'sending', 'unknown')) then
    if to_regprocedure('public.zella_recipient_timezone(uuid,uuid)') is not null then
      execute 'select public.zella_recipient_timezone($1, $2)' into v_tz using a.customer_id, a.business_id;
    end if;
    v_tz := coalesce((select z.name from pg_timezone_names z where z.name = v_tz),
                     (select z.name from pg_timezone_names z where z.name = a.timezone),
                     (select z.name from pg_timezone_names z join public.businesses b on b.timezone = z.name where b.id = a.business_id),
                     'America/New_York');
    v_local := now() at time zone v_tz;
    v_due := case when v_local::time >= time '07:00' and v_local::time < time '21:00' then now()
                  else ((case when v_local::time >= time '21:00' then v_local::date + 1 else v_local::date end) + time '07:00') at time zone v_tz end;
    v_template := case when r.kind = 'confirmation' then 'appointment_confirmation' else 'appointment_reminder' end;
    if a.start_time - v_due >= interval '1 hour'
       -- only the templates this business could be sent with: its own, its industry's, the platform's, exactly the rows
       -- zella_resolve_template chooses from (TEN-8: another business's rows never decide this one's catch-up)
       and exists (select 1 from public.message_templates t join public.businesses b on b.id = a.business_id
                    where t.key = v_template and t.channel = r.channel and t.status = 'active'
                      and (t.business_id = a.business_id or (t.business_id is null and (t.industry_id = b.industry_id or t.industry_id is null))))
       and not exists (
         select 1 from (select distinct t.locale from public.message_templates t join public.businesses b on b.id = a.business_id
                         where t.key = v_template and t.channel = r.channel and t.status = 'active'
                           and (t.business_id = a.business_id or (t.business_id is null and (t.industry_id = b.industry_id or t.industry_id is null)))) l
          cross join lateral (select (public.zella_resolve_template(a.business_id, v_template, r.channel, l.locale)).body) w
          where w.body is not null
            and (w.body not like '%{{date}}%' or w.body not like '%{{time}}%'
                 or w.body ~* '(tomorrow|today|tonight|this (morning|afternoon|evening)|in [0-9]+ (hour|day|minute)|ma(ñ|n)ana|hoy|esta (noche|tarde)|en [0-9]+ (hora|d(í|i)a|minuto))')) then
      update public.appointment_reminders set status = 'pending', due_at = v_due, error = null where id = r.id;
    end if;
  end if;
  select status into v_status from public.appointment_reminders where id = r.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (r.business_id, auth.uid(), 'reminder.reconciled', 'appointment_reminder', r.id, jsonb_build_object('status', 'unknown'),
          jsonb_build_object('status', v_status, 'sent', p_sent,
                             'note_given', nullif(btrim(coalesce(p_note, '')), '') is not null));
  return jsonb_build_object('id', r.id, 'status', v_status);
end $function$;
revoke all on function public.zella_reminder_reconcile(uuid, boolean, text) from public, anon;
grant execute on function public.zella_reminder_reconcile(uuid, boolean, text) to authenticated, service_role;

-- 6. zella_reminder_channel_stale(reminder): true when the reminder's channel is not the one its active automation sends
--    with now (the business changed it since the row was queued), and the claim's own fallback (the automation's
--    channel can't reach the customer, the row's can) does not explain it. The claim skips such a row
--    (channel_changed) and the reconcile never requeues one (CodeAnt P2 on #677). Server only.
create or replace function public.zella_reminder_channel_stale(p_reminder_id uuid) returns boolean
language plpgsql stable security definer set search_path = public as $function$
declare r record; c record; v_auto text; v_phone_ok boolean; v_email_ok boolean;
begin
  select * into r from public.appointment_reminders where id = p_reminder_id;
  if not found then return false; end if;
  select case when coalesce(x.trigger_config ->> 'channel', 'sms') = 'email' then 'email' else 'sms' end into v_auto
    from public.automations x
   where x.business_id = r.business_id and x.status = 'active'
     and x.trigger_type = case when r.kind = 'reminder' then 'appointment_reminder' else 'appointment_confirmation' end
   limit 1;
  if v_auto is null or v_auto = r.channel then return false; end if;   -- no automation: the claim's automation_off check
  -- the customer of the reminder's own business only (TEN-3): a row linked to another business's customer reads nothing
  select * into c from public.customers where id = r.customer_id and business_id = r.business_id;
  v_phone_ok := public.zella_digits(c.phone) is not null and not coalesce(c.do_not_sms, false);
  v_email_ok := public.zella_valid_email(c.email) and not coalesce(c.do_not_email, false);
  return not ((v_auto = 'sms' and r.channel = 'email' and not v_phone_ok and v_email_ok)
           or (v_auto = 'email' and r.channel = 'sms' and not v_email_ok and v_phone_ok));
end $function$;
revoke all on function public.zella_reminder_channel_stale(uuid) from public, anon, authenticated, service_role;

-- 7. the claim (zella_claim_reminders: production's, sql/zella_reminder_times.sql's or sql/zella_contact_window.sql's) skips a stale-channel reminder:
--    one exact edit after the reachability check, the version it replaces archived first; the result must be exactly
--    that version with the edit (nothing else in it changes)
do $$
declare s constant text := 'public.zella_claim_reminders(integer,text)'; d text := pg_get_functiondef(s::regprocedure);
  -- production's; sql/zella_reminder_times.sql's; sql/zella_contact_window.sql's (on reminder_times', earlier in
  -- docs/admin/deploy-order.txt, so the claim this file meets in that order)
  bases constant text[] := array['dc0b1d2db6e560936555f28172dabab7', 'cbe05693c4237422400b37b7abe4dff2', 'f43db5aebd8b19abd1189a7423478cab'];
  o constant text := $o$    v_email_ok := public.zella_valid_email(c.email) and not coalesce(c.do_not_email, false);
$o$;
  n constant text := $n$    v_email_ok := public.zella_valid_email(c.email) and not coalesce(c.do_not_email, false);
    /* zella_reminder_unknown: a reminder on a channel its automation no longer sends with is never sent, whichever path
       queued it (CodeAnt P2 on #677) */
    if public.zella_reminder_channel_stale(r.id) then
      update public.appointment_reminders set status = 'skipped', error = 'channel_changed' where id = r.id; continue;
    end if;
$n$;
  a record;
begin
  select * into a from public.zella_function_archive where migration = 'zella_reminder_unknown' and signature = s;
  if found and a.definition_md5 = any (bases) and md5(d) = md5(replace(a.definition, o, n)) then return; end if;   -- already this file's
  if not (md5(d) = any (bases)) then
    raise exception 'VERSION_MISMATCH: % is not production''s, sql/zella_reminder_times.sql''s or sql/zella_contact_window.sql''s version (md5 %)', s, md5(d);
  end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception 'VERSION_MISMATCH: % reachability check not found once', s; end if;
  delete from public.zella_function_archive where migration = 'zella_reminder_unknown' and signature = s;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_reminder_unknown', s, d, md5(d));
  execute replace(d, o, n);
  if md5(pg_get_functiondef(s::regprocedure)) <> md5(replace(d, o, n)) then
    raise exception 'PATCH_FAILED: % is not the archived version with this file''s edit', s;
  end if;
end $$;

-- the operations overview counts unknown reminders (OBS-4): exact text replacement, production's version archived
do $$
declare s constant text := 'public.zella_admin_messaging_overview(timestamptz,timestamptz)'; d text := pg_get_functiondef(s::regprocedure);
  o constant text := $o$      'reminders_failed_7d', (select count(*) from public.appointment_reminders where status = 'failed' and created_at > now() - interval '7 days'),$o$;
  n constant text := $n$      'reminders_failed_7d', (select count(*) from public.appointment_reminders where status = 'failed' and created_at > now() - interval '7 days'),
      'reminders_unknown', (select count(*) from public.appointment_reminders where status = 'unknown'),   /* zella_reminder_unknown: ARC-4, OBS-4 */$n$;
begin
  if md5(d) = 'b9f11dc598915131f450eaaa2fc7a02a' then return; end if;
  if md5(d) <> 'c845850aab5be0ca467bfb44a9a1eb76' then   -- production's version only (DB-3)
    raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', s, md5(d);
  end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', s; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_reminder_unknown', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, o, n);
  if md5(pg_get_functiondef(s::regprocedure)) <> 'b9f11dc598915131f450eaaa2fc7a02a' then
    raise exception 'PATCH_FAILED: % is not this file''s version after the edit', s;
  end if;
end $$;

-- 8. the replans never write a reminder beside an unknown one (the owner, 20 Dec 2026): zella_replace_reminders (a moved
--    booking), zella_resync_reminders (changed settings, through zella_replan_reminders) and the reconcile all plan
--    through zella_schedule_reminders. Its "pending" insert already meets the live index (unknown covered, step 5), but
--    a time that can't land in its window is inserted as 'skipped', which no live index covers: a second row (another
--    id) for the same booking, kind and hours beside the unknown one. One exact edit: that insert also skips a slot an
--    unknown reminder holds. Production's version only (md5 guarded, DB-3), archived first; the result must be exactly
--    that version with the edit. Missing (production before sql/zella_reminder_times.sql, the "before" base of
--    tests/reminder_unknown): nothing to edit, as there the replans write only pending rows, which the live index
--    (step 5) already keeps away from an unknown one
do $$
declare s constant text := 'public.zella_schedule_reminders(uuid,jsonb,text)'; d text;
  base constant text := '373e5586e6e45137b6a05b153f64f0ad';   -- production's (sql/zella_reminder_times.sql)
  o constant text := $o$                           and x.hours_before = p.hours_before and x.error = p.skipped and x.due_at = p.due_at);
$o$;
  n constant text := $n$                           and x.hours_before = p.hours_before and x.error = p.skipped and x.due_at = p.due_at)
         /* zella_reminder_unknown: never beside an unknown reminder for the same booking, kind and hours (the owner, 20 Dec 2026) */
         and not exists (select 1 from public.appointment_reminders u where u.appointment_id = a.id and u.kind = 'reminder' and u.status = 'unknown'
                           and coalesce(u.hours_before, 0) = coalesce(p.hours_before, 0));
$n$;
  a record;
begin
  if to_regprocedure(s) is null then return; end if;
  d := pg_get_functiondef(s::regprocedure);
  select * into a from public.zella_function_archive where migration = 'zella_reminder_unknown' and signature = s;
  if found and a.definition_md5 = base and md5(a.definition) = base and md5(d) = md5(replace(a.definition, o, n)) then return; end if;   -- already this file's
  if md5(d) <> base then
    raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', s, md5(d);
  end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception 'VERSION_MISMATCH: % skipped insert not found once', s; end if;
  delete from public.zella_function_archive where migration = 'zella_reminder_unknown' and signature = s;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_reminder_unknown', s, d, md5(d));
  execute replace(d, o, n);
  if md5(pg_get_functiondef(s::regprocedure)) <> md5(replace(d, o, n)) then
    raise exception 'PATCH_FAILED: % is not the archived version with this file''s edit', s;
  end if;
end $$;

do $$ begin
  if md5(pg_get_functiondef('public.zella_reminder_reconcile(uuid,boolean,text)'::regprocedure)) <> '87d1fed406bbe36449f643aa1652fef5' then
    raise exception 'PATCH_FAILED: zella_reminder_reconcile is not this file''s version (md5 %)', md5(pg_get_functiondef('public.zella_reminder_reconcile(uuid,boolean,text)'::regprocedure));
  end if;
  if md5(pg_get_functiondef('public.zella_admin_messaging_overview(timestamptz,timestamptz)'::regprocedure)) <> 'b9f11dc598915131f450eaaa2fc7a02a' then
    raise exception 'PATCH_FAILED: zella_admin_messaging_overview is not this file''s version (md5 %)', md5(pg_get_functiondef('public.zella_admin_messaging_overview(timestamptz,timestamptz)'::regprocedure));
  end if;
  if to_regprocedure('public.zella_schedule_reminders(uuid,jsonb,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_schedule_reminders(uuid,jsonb,text)'))) <> '3250ea4b46151f99c74bcf3d41aa2858' then
    raise exception 'PATCH_FAILED: zella_schedule_reminders is not this file''s version (md5 %)', md5(pg_get_functiondef(to_regprocedure('public.zella_schedule_reminders(uuid,jsonb,text)')));
  end if;
  if md5(pg_get_functiondef('public.zella_reminder_channel_stale(uuid)'::regprocedure)) <> '8095280e7ac228c5bd82bc62aa09a3c1' then
    raise exception 'PATCH_FAILED: zella_reminder_channel_stale is not this file''s version';
  end if;
  if md5(pg_get_functiondef('public.zella_hold_reminder(uuid,uuid,text,text)'::regprocedure)) <> '4e79415c5342acb84ab4b112f45b7a6d' then
    raise exception 'PATCH_FAILED: zella_hold_reminder is not this file''s version (md5 %)', md5(pg_get_functiondef('public.zella_hold_reminder(uuid,uuid,text,text)'::regprocedure));
  end if;
end $$;
commit;
