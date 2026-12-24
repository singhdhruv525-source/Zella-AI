-- Zella Voice: the last check before a provider reads a number nobody has saved as a customer by the one opt-out rule (NN-8, ARC-7, D-247,
--   and the owner's rulings on #728). Found by tests/consent_tie_opt_out on production now, 23 Dec 2026.
-- WHY: zella_send_refused (sql/zella_opt_out_at_send.sql) asks zella_can_contact about a customer, but for a caller who is no customer yet it took
--   the newest contact_consents row itself. An opt-in and an opt-out at the same moment left it to chance which one counted, and an opt-in
--   dated in the future (a bad clock or import), or one a merge brought in dated after the merge, counted at once. So a call could go to
--   a number that said STOP.
-- WHAT: that one lookup now goes through zella_consent_latest, as every other path's does. The same rule in every case: at the same moment
--   the opt-out wins; an opt-out counts whatever its date; an opt-in counts from its time. A real later START still lets contact begin again.
--   Nothing else in the function changes, and nothing changes for a customer.
-- EMAIL TO AN ADDRESS THAT IS NO CUSTOMER RECORD: this check has no answer for one (no address is passed to it), and none is needed (looked at
--   24 Dec 2026). A business's emails all go through email_messages, whose zella_dispatch_destination_guard refuses an outgoing email
--   without a customer unless it goes to an active member of that business; with a customer it goes to that customer's own address, and
--   zella_can_contact reads opt-outs by that address too. A customer deleted while an email waits makes it blocked. Looked at: the three
--   writers of outgoing email (zella_log_outbound_email, zella_inbox_reply, which needs a customer, and zella_email_send_begin), both
--   senders in n8n (reminders and follow ups, which also cover leads and forms), the inbound email flow (it sends nothing), and the platform's
--   own emails (platform_emails, admin alerts, sign-in and team invitations), which go to a business's own people, applicants and Zella Voice
--   staff, never to a business's customers or leads. tests/send_refused_opt_out checks the refusal. A new path to such an address needs this check first.
-- VERSION GUARD (DB-3): production's version of the function (its original in zella_function_archive) or this file's; otherwise
--   VERSION_MISMATCH and nothing changes. No table, row or permission changes. Safe to run twice (DB-2).
-- NEEDS: sql/zella_opt_out_at_send.sql and sql/zella_consent_tie_opt_out.sql (both applied).
-- TESTS: tests/send_refused_opt_out/run.sh, tests/consent_tie_opt_out/run.sh. Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_send_refused_opt_out_rollback.sql (exact). DEPLOY: with the owner's approval (NN-4). Database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $do$
declare sig constant text := 'public.zella_send_refused(uuid,uuid,text,text,jsonb,text)'; v text; d text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure(sig) is null
     or to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)') is null then raise exception 'VERSION_MISMATCH: something this file needs is missing'; end if;
  d := pg_get_functiondef(to_regprocedure(sig)); v := md5(d);
  if v = 'c7765390c1e6c1e6b084fb84a76f00a1' then
    if not exists (select 1 from public.zella_function_archive where migration = 'zella_send_refused_opt_out' and signature = sig and definition_md5 = '7acbfad3da949b9e64eb44ee17bd4105') then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing', sig;
    end if;
    return;   -- applied already
  end if;
  if v <> '7acbfad3da949b9e64eb44ee17bd4105' then raise exception 'VERSION_MISMATCH: % is not the version this file replaces (md5 %)', sig, v; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_send_refused_opt_out', sig, d, v);
  execute replace(d, $old$    if (select k.status from public.contact_consents k where k.business_id = p_business_id and k.channel = p_channel and k.purpose = p_purpose
          and k.phone_digits = public.zella_digits(p_number) order by k.recorded_at desc limit 1) = 'opted_out' then return 'opted_out'; end if;
$old$, $new$    -- by the one rule (zella_consent_latest, D-247): at the same moment the opt-out wins, and an opt-in dated in the future doesn't count yet
    if public.zella_consent_latest(p_business_id, null, public.zella_digits(p_number), null, p_channel, p_purpose) = 'opted_out' then return 'opted_out'; end if;
$new$);
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> 'c7765390c1e6c1e6b084fb84a76f00a1' then raise exception 'VERSION_MISMATCH: the edit of % gave another version', sig; end if;
end $do$;
commit;
