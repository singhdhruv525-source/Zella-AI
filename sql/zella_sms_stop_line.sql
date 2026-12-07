-- Zella Voice: every text says how to stop (owner decision D-245, 6 Dec 2026, "Fix both ways"; COM-7, NN-8, AI-22).
-- WHY: zella_save_template (a business's text templates) saved SMS bodies with no stop wording at all, and the admin
--   template functions checked only marketing texts, and only for any word containing "stop". Replying STOP always
--   works, but COM-7 requires every text to say how.
-- WHAT:
--   1. One wording and one rule (owner decision D-250, 7 Dec 2026, which replaced detecting stop wording; CodeAnt P2 on
--      #727: "You must not text STOP" passed the detection). zella_sms_stop_line(locale) is the one wording:
--      " Reply STOP to opt out." or " Responda STOP para cancelar.". zella_sms_has_stop_line(body, locale) is true only
--      when the text holds the exact line of either language (D-251), word for word (case included), as its own sentence
--      (zella_sms_stop_line_at: after the start, a line end, or ". ! ?" and a space; before the end or whitespace;
--      the coordinator's ruling on #727, so "Don't Reply STOP to opt out." is not it); any other wording,
--      negated or not ("Don't reply STOP", "Reply STOP to stop"), or in another case, is not the line. STOP is
--      the keyword the inbound handler honors in every language, whatever the text says.
--   2. At save (D-250): a text template is never refused for a missing line. zella_save_template,
--      zella_admin_template_save and zella_admin_template_create (the only writers of message_templates bodies) save it
--      as typed; the admin functions' earlier marketing-only refusal (SMS_NEEDS_STOP) is removed. A business's text is
--      still refused over 1600 characters (BODY_LENGTH).
--   3. At sending: zella_resolve_template, where every template text is read for sending (zella_prepare_sms) and
--      previewed (zella_preview_template), adds the line when a text template on file lacks the exact line, in the
--      template's language, after a space when the text ends with ". ! ?", else on its own line
--      (zella_sms_add_stop_line, also used by the inbox reply), so it is always its own sentence; one that has it
--      never gets a second. The stored templates are never rewritten.
--   4. Typed inbox replies (zella_inbox_reply; owner D-245 (b)): the line is added at most once per business, customer
--      number and the business's local day (DB-10), in the business's language, and only when the reply lacks it. The
--      day counts as "line given" only once a reply carrying the exact line reached sent or delivered (confirmed_at,
--      set by the release trigger, which adds or takes over the day's row; a confirmed row is never deleted; the
--      coordinator's rulings on #727, COM-7, NN-8): until then every reply carries the line.
--      zella_sms_stop_line_days (one row per business, hashed number and day, its primary key) decides it race-free
--      (INSERT ... ON CONFLICT DO NOTHING; DB-8). It keeps only what's needed (PRV-4, PRV-5, SCL-3): a keyed hash of the
--      business id and the number, never the number, and the business's days older than two are purged on its next
--      write, so a customer erasure has nothing lasting to miss. Member alert texts (zella_claim_staff_sms) are exempt.
--      The key (owner decision D-249, 7 Dec 2026; CodeAnt on #727): a plain sha256 of the business id (not secret) and a
--      number could be reversed by guessing from a leaked table or backup, so the day key is the shared
--      zella_contact_key (sql/zella_contact_key.sql, applied first; #726 shares it), an HMAC-SHA256 keyed with the vault
--      secret 'zella_contact_hash_key' that the owner enters before applying (docs/admin/DEPLOY_ORDER.md). With no key
--      (missing or empty) it gives NULL: every typed reply then carries the line and no day is written, never an
--      unkeyed hash (fails safe; COM-7, NN-8). Switch-over: a day row written by an earlier build of this file under
--      the old plain key (only on test copies; this file is not applied in production) never matches a new key, so at
--      worst one extra stop line that day; such rows are not migrated and go with the two day purge.
--      The day row names the reply that reserved it (message_id; CodeAnt P2 on #727, the coordinator's ruling (a)), and
--      only that message, ending in any status but queued, sent or delivered, releases it: a later reply that already
--      carried the line and failed releases nothing. The column is added to the table in this file itself, which is
--      new and not applied in production (expanded in place before any release, not a change to an applied file). Its
--      foreign key is (business_id, message_id) to sms_messages (business_id, id) (TEN-5), a unique key this file adds
--      to sms_messages unless it is there (recorded; the rollback drops only the one this file made). The normal path
--      is the owner's own step before this file: the index built CONCURRENTLY (DEPLOY_ORDER step 0b), taken over here
--      by ADD CONSTRAINT ... UNIQUE USING INDEX. Either way ADD CONSTRAINT takes an ACCESS EXCLUSIVE lock on
--      sms_messages, and the foreign key and the release trigger lock it too: reads and writes on sms_messages are
--      blocked until the file commits. Every lock waits at most 5 seconds (lock_timeout): when the table is busy the
--      file fails, changing nothing, and is run again.
--   5. The line always fits (CodeAnt P2 on #727): a text is at most 1600 characters, and the line is never cut off.
--      zella_sms_fit(body) keeps a longer text's last exact line (English or Spanish) whole wherever it sits (and a
--      confirmation code sentence just before it), moved to the end, and shortens the rest before it, marked with three
--      plain dots (a text without the line is cut at 1600 as before, and the log then refuses it). zella_prepare_sms (production's, sql/zella_live_switches.sql's, sql/zella_contact_window.sql's or
--      sql/zella_texting_sender.sql's version, one exact edit) fits the rendered text it returns for sending. zella_resolve_template fits a template with its added
--      line; zella_log_outbound_sms (production's, sql/zella_texting_sender.sql's or sql/zella_texting_range_guard.sql's
--      version, one exact edit) refuses a text without the exact line of either language (SMS_NEEDS_STOP) and fits
--      instead of cutting at 1600 (typed inbox replies, under D-245 (b)'s once-a-day rule, and member alerts never pass
--      through it); zella_save_template refuses a text over 1600
--      (BODY_LENGTH, as the admin saves already do); zella_inbox_reply refuses a typed reply over 1600, or that would pass 1600 with
--      the line (MESSAGE_TOO_LONG): the sender's words are never cut.
-- LANGUAGE (owner decision D-251, 7 Dec 2026; CodeAnt P2 on #727): templates resolve the default locale by design (the AI
--   adapts the language to the customer, not the template); the exact stop line in either English or Spanish counts
--   (D-250); templates add the missing line in English; typed inbox replies use the business's language until the
--   customer-language follow-up (remembering each customer's language for AI replies and the stop line).
-- VERSION GUARD (DB-3; main's versions only, conduct 20): production's versions of the eight functions (or the listed pending ones), each edited by
--   exact text and checked against its result; the new functions and table absent or this file's; zella_contact_key
--   present and exactly sql/zella_contact_key.sql's. Anything else: VERSION_MISMATCH, nothing changes. Originals in
--   zella_function_archive.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. Safe to run twice (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged; the new functions are callable by nobody but the database owner, and the new table
--   is server only (row security on, no grants).
-- VERIFY: tests/sms_stop_line/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_sms_stop_line_rollback.sql (exact; refuses ROLLBACK_DRIFT on any drift). It leaves the
--   shared zella_contact_key, which this file never creates (sql/rollback/zella_contact_key_rollback.sql drops it).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- every table lock below waits at most 5 seconds (coordinator's ruling on #727): with sms_messages busy, the file fails
-- and can be run again, rather than queueing behind it while every text waits behind the file
set local lock_timeout = '5s';

create temp table zella_sms_stop_versions (sig text primary key, froms text[] not null, tos text[] not null, edits jsonb not null) on commit drop;
insert into zella_sms_stop_versions values
  -- the outbound log keeps at most 1600 characters; it shortens the text before its stop line, never cutting the line
  -- (CodeAnt P2 on #727). Production's version, sql/zella_texting_sender.sql's or sql/zella_texting_range_guard.sql's
  -- (both earlier in docs/admin/deploy-order.txt; each holds the cut once)
  ('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)',
   array['cd8574c3645cfd3137b0641806a3ae2c', 'd4822732a8572cb7b921278f3398c90f', '38ed4d6c3e7392c555172d4cfcc7f5e0'],
   array['e33b6272cc3ec06e59685e3ac84c7ae6', 'e0da1b39d78d6334df92c52c1cdb7467', 'd44ad95c09b3895f34601b5c265dae78'],
   jsonb_build_array(jsonb_build_array($o7$left(p_body, 1600),$o7$, $n7$public.zella_sms_log_body(p_body),$n7$))),
  -- the text actually sent: zella_prepare_sms fills the variables and the code sentence after the template is read, so
  -- its rendered body is fitted too (the coordinator on #727). Production's version, sql/zella_live_switches.sql's,
  -- sql/zella_contact_window.sql's or sql/zella_texting_sender.sql's (all earlier in docs/admin/deploy-order.txt)
  -- production's current version is 8d7704f5 (sql/zella_message_gate_no_plan.sql's, applied 29 Nov 2026, the last
  -- file in sql/MANIFEST); sql/zella_caller_verification.sql's 038dad2c, the version before it, is refused on purpose
  -- (VERSION_MISMATCH; CodeAnt P1 on #727, coordinator's ruling, conduct 20): roll message_gate forward first
  ('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)',
   array['8d7704f5f3400e7242fe00caede48b90', 'd4d29b8c4ae326b01873024e20180de1', 'b2189a1192db5b1148e99993408e9c6f', '9e02db2e835824ad6748e66d8293de95'],
   array['a5e0c67e3eb9bcaa1ad88f13380860f0', '4724dbb5adca331d7074fdfdd2b59f17', '57a87a76d551898afe5d6c8c6ade47e0', 'b99cfa39e0e6d52c9ce7103d8734fb15'],
   jsonb_build_array(jsonb_build_array($o8$    'body', v_body, 'template_id', t.id,$o8$, $n8$    'body', public.zella_sms_finish(v_body, v_raw is not null), 'template_id', t.id,$n8$),
                     -- a partial placeholder ("{{" with no "}}", or the reverse) is unfilled too (CodeAnt P2 on #727)
                     jsonb_build_array($o9$  if v_body ~ '\{\{[^}]*\}\}' then$o9$, $n9$  if cardinality(public.zella_template_unfilled(v_body)) > 0 then$n9$))),
  -- the preview shows what would be sent: rendered, then fitted, by the same finisher as zella_prepare_sms (CodeAnt P2 on
  -- #727). Production's version
  ('public.zella_preview_template(uuid,text,text,jsonb)',
   array['3f806488101f268a29e34ed2315bf398'], array['58bf889ab3f5cbfbaf259080ca1539d1'],
   jsonb_build_array(jsonb_build_array($o10$'subject', nullif(v_subject, ''), 'body', v_body, 'missing'$o10$,
                                       $n10$'subject', nullif(v_subject, ''), 'body', case when p_channel = 'sms' then public.zella_sms_finish(v_body, false) else v_body end, 'missing'$n10$),
                     -- the same checker as the send: complete and partial unfilled placeholders (CodeAnt P2 on #727; ARC-7)
                     jsonb_build_array($o11$  select array_agg(distinct m[1]) into v_missing from regexp_matches(v_body || ' ' || v_subject, '\{\{([^}]*)\}\}', 'g') m;$o11$,
                                       $n11$  v_missing := nullif(public.zella_template_unfilled(v_body || ' ' || v_subject), '{}');$n11$))),
  ('public.zella_save_template(uuid,text,text,text,text,text)', array['b837a4c4bc85e55aeb32c5bb5430fb40'], array['0f9054e997da68c47588b8a8f90863e2'],
   jsonb_build_array(jsonb_build_array($o1$  if p_body ~* '\$[0-9]|[0-9]\s*(usd|dollars)' then raise exception 'NO_PRICES'; end if;$o1$,
     $n1$  if p_body ~* '\$[0-9]|[0-9]\s*(usd|dollars)' then raise exception 'NO_PRICES'; end if;
  -- a text without the stop line is saved as typed; the exact line is added when it is sent (owner D-250, COM-7).
  -- A text is at most 1600 characters, its stop line included (CodeAnt P2 on #727): a stable code, not the table's check
  if p_channel = 'sms' and length(p_body) > 1600 then raise exception 'BODY_LENGTH'; end if;$n1$))),
  ('public.zella_admin_template_save(uuid,text,text,text)', array['f450f6f47333d8198151ae5c5d33523c'], array['7e6bfc9a7fb6fec7fb1c14ea23b2db80'],
   jsonb_build_array(jsonb_build_array($o2$  if t.channel = 'sms' and t.purpose = 'marketing' and v_body !~* 'stop' then raise exception 'SMS_NEEDS_STOP'; end if;$o2$,
     $n2$  -- a text without the stop line is saved as typed; the exact line is added when it is sent (owner D-250, COM-7)$n2$))),
  ('public.zella_admin_template_create(text,text,uuid,text,text,text,text)', array['f28fd02113f908cd6f5fee54f274ca19'], array['4b0fa53fa6abe9521dfcb839884b272b'],
   jsonb_build_array(jsonb_build_array($o3$  if p_channel = 'sms' and base.purpose = 'marketing' and v_body !~* 'stop' then raise exception 'SMS_NEEDS_STOP'; end if;$o3$,
     $n3$  -- a text without the stop line is saved as typed; the exact line is added when it is sent (owner D-250, COM-7)$n3$))),
  ('public.zella_inbox_reply(uuid,text,text)', array['8b59e8f3657afdc7097cffd4a2bd5932'], array['de7d6a964ff070b3dc35a71447a165ca'],
   jsonb_build_array(
     jsonb_build_array($o4$declare c public.conversations; p public.customers; v_biz public.businesses; v_msg uuid;$o4$,
       $n4$declare c public.conversations; p public.customers; v_biz public.businesses; v_msg uuid; v_text text; v_lang text; v_add boolean; v_key text; v_reserved boolean := false; v_sms uuid;$n4$),
     jsonb_build_array($o5$    select * into v_biz from public.businesses where id = c.business_id;
    insert into public.sms_messages (business_id, customer_id, conversation_id, direction, status, from_number, to_number, message_body)
    values (c.business_id, p.id, c.id, 'outbound', 'queued', coalesce(v_biz.phone, ''), p.phone, trim(p_body));$o5$,
       $n5$    select * into v_biz from public.businesses where id = c.business_id;
    -- zella_sms_stop_line (owner D-245 (b)): the stop line at most once per business, number and the business's local
    -- day, in its language, only when the reply lacks it; the day's row decides it, race-free
    v_text := trim(p_body);
    -- every typed reply fits in one text of 1600 characters, with or without the line (CodeAnt P2s on #727): the
    -- sender's words are never cut
    if length(v_text) > 1600 then raise exception 'MESSAGE_TOO_LONG'; end if;
    v_lang := coalesce((select l.primary_language from public.business_languages l where l.business_id = c.business_id), 'en-US');
    -- the day is recorded by every reply, one that already carries the line too (CodeAnt P2 on #727), so a later reply
    -- that day never adds it again; the line is added only to the day's first reply, and only when that reply lacks it
    begin
      -- only what's needed (PRV-4, PRV-5, SCL-3): a keyed hash of the business and the number (owner D-249), never the
      -- number, and this business's days older than two are purged here. The number is the full one (CodeAnt P2 on
      -- #727): all its digits, a ten digit US number with its leading 1, so two numbers that share their last ten digits
      -- never share a day
      delete from public.zella_sms_stop_line_days
       where business_id = c.business_id and local_day < (now() at time zone coalesce(v_biz.timezone, 'America/New_York'))::date - 2;
      v_key := public.zella_sms_stop_line_key(c.business_id, p.phone);
      if v_key is null then
        v_add := true;   -- no key configured (D-249): every reply carries the line and no day is recorded (COM-7, NN-8)
      else
        insert into public.zella_sms_stop_line_days (business_id, number_hash, local_day)
        values (c.business_id, v_key, (now() at time zone coalesce(v_biz.timezone, 'America/New_York'))::date)
        on conflict do nothing returning true into v_reserved;
        v_reserved := coalesce(v_reserved, false);   -- this reply reserved the day: its message is named on the row below
        -- the day counts as "line given" only once a reply with the line reached sent or delivered (confirmed_at, set by
        -- the release trigger; the coordinator's ruling on #727, COM-7, NN-8): until then every reply carries the line
        v_add := not exists (select 1 from public.zella_sms_stop_line_days d
                              where d.business_id = c.business_id and d.number_hash = v_key and d.confirmed_at is not null
                                and d.local_day = (now() at time zone coalesce(v_biz.timezone, 'America/New_York'))::date);
      end if;
      if coalesce(v_add, false) and not public.zella_sms_has_stop_line(v_text, v_lang) then
        -- with the line the text must still fit in 1600 characters: the sender's words are never cut (CodeAnt P2 on #727)
        if length(public.zella_sms_add_stop_line(v_text, v_lang)) > 1600 then raise exception 'MESSAGE_TOO_LONG'; end if;
        v_text := public.zella_sms_add_stop_line(v_text, v_lang);
      end if;
    end;
    insert into public.sms_messages (business_id, customer_id, conversation_id, direction, status, from_number, to_number, message_body)
    values (c.business_id, p.id, c.id, 'outbound', 'queued', coalesce(v_biz.phone, ''), p.phone, v_text)
    returning id into v_sms;
    -- the day row names the reply that reserved it, so only that message releases it (CodeAnt P2 on #727; the
    -- coordinator's ruling (a)); same business, key and day, the row this transaction just wrote
    if v_reserved then
      update public.zella_sms_stop_line_days set message_id = v_sms
       where business_id = c.business_id and number_hash = v_key
         and local_day = (now() at time zone coalesce(v_biz.timezone, 'America/New_York'))::date;
    end if;$n5$),
     jsonb_build_array($o6$  values (c.id, 'agent', 'text', trim(p_body), jsonb_build_object('sent_by', auth.uid(), 'delivery', 'queued'))$o6$,
       $n6$  values (c.id, 'agent', 'text', coalesce(v_text, trim(p_body)), jsonb_build_object('sent_by', auth.uid(), 'delivery', 'queued'))$n6$)));

do $$
declare r record; d text; v_def text; v_md5 text; v_path text := current_setting('search_path');
begin
  if to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  -- every function this file changes, the replaced zella_resolve_template included, is in exactly one of two states, as
  -- the rollback reads them (CodeAnt P2 on #727): not yet changed (one of the versions it was written for, nothing
  -- archived), or this file's (the result paired with the archived original, which must be intact). Anything else,
  -- an already applied function with its original missing or changed included, is VERSION_MISMATCH
  for r in select v.sig, v.froms, v.tos from zella_sms_stop_versions v
           union all select 'public.zella_resolve_template(uuid,text,text,text)', array['952a14d561fc8abcb068140a24730370'], array['0f6401234a05f724230482b58ac6b51f'] loop
    if to_regprocedure(r.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', r.sig; end if;
    d := md5(pg_get_functiondef(r.sig::regprocedure));
    select a.definition, a.definition_md5 into v_def, v_md5 from public.zella_function_archive a where a.migration = 'zella_sms_stop_line' and a.signature = r.sig;
    if not ((v_md5 is null and d = any (r.froms))
            or (v_md5 is not null and md5(v_def) = v_md5 and v_md5 = any (r.froms) and d = r.tos[array_position(r.froms, v_md5)])) then
      raise exception 'VERSION_MISMATCH: % or its archived original is not a state this file was written for (%)', r.sig, d;
    end if;
  end loop;
  -- the shared keyed hash (owner D-249): sql/zella_contact_key.sql, applied first, exactly
  if to_regprocedure('public.zella_contact_key(uuid,text)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_contact_key(uuid,text)'))) <> '1672d9ff20360aff0a7a7c11d1418cfd' then
    raise exception 'VERSION_MISMATCH: zella_contact_key is missing or not sql/zella_contact_key.sql''s (apply that file first)';
  end if;
  if (to_regprocedure('public.zella_template_unfilled(text)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_template_unfilled(text)'))) <> '061600192c3ae4ec7b1acb21457f6b93')
     or (to_regprocedure('public.zella_sms_finish(text,boolean)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sms_finish(text,boolean)'))) <> '3b4a12af20c6181d5fdbcff511d0d4de')
     or (to_regprocedure('public.zella_sms_log_body(text)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sms_log_body(text)'))) <> 'ad22144667a95c5388883ec4084af2fd')
     or (to_regprocedure('public.zella_sms_stop_line_key(uuid,text)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sms_stop_line_key(uuid,text)'))) <> '2250885d191adc68daeb784d0546e75a')
     or (to_regprocedure('public.zella_sms_stop_line_release_trg()') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sms_stop_line_release_trg()'))) <> 'dae6f18068adfba72e3f6de2693fe250')
     or exists (select 1 from pg_trigger g where g.tgrelid = 'public.sms_messages'::regclass and g.tgname = 'zella_sms_stop_line_release'
                  and md5(replace(pg_get_triggerdef(g.oid), 'EXECUTE FUNCTION public.', 'EXECUTE FUNCTION ')) is distinct from 'ed8829153b1153f06a2b5f12bdce1f65')
     or (to_regprocedure('public.zella_sms_stop_line_at(text,text)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sms_stop_line_at(text,text)'))) <> '70b45e143b2fcec537693fb2092542e5')
     or (to_regprocedure('public.zella_sms_add_stop_line(text,text)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sms_add_stop_line(text,text)'))) <> '87c62bc8b15e85df639ba4917bb958ab')
     or (to_regprocedure('public.zella_sms_stop_last(text)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sms_stop_last(text)'))) <> 'f7d03b1cb04747d7439acc18dfe39558')
     or (to_regprocedure('public.zella_sms_code_before_stop(text)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sms_code_before_stop(text)'))) <> 'fee9b5d4e5e4dde9f10391c69a2ccda1')
     -- the phrase detection an earlier build of this file made (test copies only) is not this file's (D-250)
     or to_regprocedure('public.zella_sms_stop_at(text,boolean)') is not null
     or (to_regprocedure('public.zella_sms_has_stop_line(text,text)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sms_has_stop_line(text,text)'))) <> '8bbcfe7e53dac3416816c28b773c14e5')
     or (to_regprocedure('public.zella_sms_stop_line(text)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sms_stop_line(text)'))) <> '9c6de7c9ba3f4b088729f0fa3eb4455d')
     or (to_regprocedure('public.zella_sms_fit(text)') is not null and md5(pg_get_functiondef(to_regprocedure('public.zella_sms_fit(text)'))) <> '6c377f609802f067968291fc11cd8b1d') then
    raise exception 'VERSION_MISMATCH: a stop line helper (zella_sms_has_stop_line, zella_sms_stop_line, zella_sms_fit or another) is not this file''s';
  end if;
  -- the day table, when there, must be exactly this file's: columns (types, not null, defaults), constraints, indexes, no
  -- trigger, no policy, owned by the role running this, row security on and not forced, no grant, its comment (CodeAnt P2
  -- on #727); names read with search_path public, then restored
  if to_regclass('public.zella_sms_stop_line_days') is not null then
    perform set_config('search_path', 'public', true);
    if (select md5(string_agg(fp_item, ',' order by fp_item)) from (
  select 'col:' || za.attname || ':' || format_type(za.atttypid, za.atttypmod) || ':' || za.attnotnull || ':' || coalesce(pg_get_expr(zd.adbin, zd.adrelid), '') as fp_item
    from pg_attribute za left join pg_attrdef zd on zd.adrelid = za.attrelid and zd.adnum = za.attnum
   where za.attrelid = to_regclass('public.zella_sms_stop_line_days') and za.attnum > 0 and not za.attisdropped
  union all select 'con:' || zk.conname || ':' || pg_get_constraintdef(zk.oid) from pg_constraint zk where zk.conrelid = to_regclass('public.zella_sms_stop_line_days')
  union all select 'idx:' || pg_get_indexdef(zi.indexrelid) from pg_index zi where zi.indrelid = to_regclass('public.zella_sms_stop_line_days')
  union all select 'trg:' || zg.tgname from pg_trigger zg where zg.tgrelid = to_regclass('public.zella_sms_stop_line_days') and not zg.tgisinternal
  union all select 'pol:' || zp.polname from pg_policy zp where zp.polrelid = to_regclass('public.zella_sms_stop_line_days')
  union all select 'sec:' || (zc.relowner = (select zr.oid from pg_roles zr where zr.rolname = current_user))::text || ':' || zc.relrowsecurity || ':' || zc.relforcerowsecurity
                 || ':' || coalesce((select string_agg(pg_get_userbyid(zx.grantee) || '=' || zx.privilege_type, ',' order by pg_get_userbyid(zx.grantee), zx.privilege_type)
                                      from aclexplode(zc.relacl) zx where zx.grantee <> zc.relowner), '')
                 || ':' || coalesce(obj_description(zc.oid, 'pg_class'), '')
    from pg_class zc where zc.oid = to_regclass('public.zella_sms_stop_line_days')) fp_s) is distinct from '19a771bdb800ba689ee721876851948e' then
      raise exception 'VERSION_MISMATCH: zella_sms_stop_line_days is not this file''s table';
    end if;
    perform set_config('search_path', v_path, true);
  end if;
end $$;

-- 1. the one wording and the one rule (owner decision D-250, 7 Dec 2026, replacing detection): the line of a language,
-- and whether a text holds it exactly, word for word, case included. Any other wording ("You must not text STOP",
-- "Don't reply STOP", a business's own "Reply STOP to stop", the other language's line) is not the line
create or replace function public.zella_sms_stop_line(p_locale text) returns text
language sql immutable set search_path = '' as $f$
  select case when lower(coalesce(p_locale, '')) like 'es%' then ' Responda STOP para cancelar.' else ' Reply STOP to opt out.' end
$f$;
-- the one rule (ARC-7; the coordinator's ruling on #727): where the exact line stands as its own sentence. It counts
-- only after the start of the text, a line end (CRLF, LF or a lone CR; spaces or tabs may follow it), or ". ! ?" and one or more spaces or
-- tabs, and only before the end of
-- the text or whitespace: "Don't Reply STOP to opt out." or "Thanks, Reply STOP to opt out." hold the words but not
-- the sentence. Every such position, in order; plain strpos, no regular expression over the body but the check of
-- what comes right before
create or replace function public.zella_sms_stop_line_at(p_body text, p_line text) returns setof integer
language plpgsql immutable set search_path = '' as $f$
declare v_from integer := 1; v_at integer; v_end integer;
begin
  if p_body is null or coalesce(p_line, '') = '' then return; end if;
  loop
    v_at := strpos(substr(p_body, v_from), p_line);
    exit when v_at = 0;
    v_at := v_at + v_from - 1;
    v_end := v_at + length(p_line);
    if (v_at = 1 or left(p_body, v_at - 1) ~ '[\r\n][ \t]*$' or left(p_body, v_at - 1) ~ '[.!?][ \t]+$')
       and (v_end > length(p_body) or substr(p_body, v_end, 1) ~ '\s') then
      return next v_at;
    end if;
    v_from := v_at + 1;
  end loop;
end $f$;
-- the exact line of either language counts, whatever the text's locale (D-250 with owner decision D-251: the AI adapts
-- the language to the customer, so a text may carry either line); p_locale is kept for its callers
create or replace function public.zella_sms_has_stop_line(p_body text, p_locale text) returns boolean
language sql immutable set search_path = '' as $f$
  select exists (select 1 from public.zella_sms_stop_line_at(p_body, btrim(public.zella_sms_stop_line('en-US'))))
      or exists (select 1 from public.zella_sms_stop_line_at(p_body, btrim(public.zella_sms_stop_line('es-US'))))
$f$;
-- where a text's last exact line (as its own sentence) starts, English or Spanish (D-250), or NULL: what the fit keeps
-- whole and the code sentence sits before
create or replace function public.zella_sms_stop_last(p_body text) returns integer
language sql immutable set search_path = '' as $f$
  select max(x) from (select public.zella_sms_stop_line_at(p_body, btrim(public.zella_sms_stop_line('en-US'))) as x
                      union all select public.zella_sms_stop_line_at(p_body, btrim(public.zella_sms_stop_line('es-US')))) s
$f$;
-- the line added to a text that lacks it, so it always stands as its own sentence: after a space when the text ends
-- with ". ! ?", else on its own line (one way for the resolver and the inbox reply, ARC-7)
create or replace function public.zella_sms_add_stop_line(p_body text, p_locale text) returns text
language sql immutable set search_path = '' as $f$
  select case when coalesce(rtrim(p_body, E' \t\r\n'), '') = '' then btrim(public.zella_sms_stop_line(p_locale))
              when rtrim(p_body, E' \t\r\n') ~ '[.!?]$' then rtrim(p_body, E' \t\r\n') || ' ' || btrim(public.zella_sms_stop_line(p_locale))
              -- on its own line, in the body's own line-end style: CRLF when the body uses it, else a lone CR when it
              -- uses that, else LF (the coordinator on #727)
              else rtrim(p_body, E' \t\r\n') || case when strpos(p_body, E'\r\n') > 0 then E'\r\n'
                                                      when strpos(p_body, E'\r') > 0 then E'\r' else E'\n' end
                   || btrim(public.zella_sms_stop_line(p_locale)) end
$f$;
-- the inbox's day key for a business and a number: the shared keyed hash (zella_contact_key, owner D-249) of the
-- business id and the full number (all its digits, a ten digit US number with its leading 1), never the number itself
-- nor a plain hash a guess could reverse (PRV-4, PRV-5); NULL when no key is configured. One implementation for the
-- reply that records the day and the trigger that releases it (ARC-7)
create or replace function public.zella_sms_stop_line_key(p_business_id uuid, p_phone text) returns text
language sql stable set search_path = '' as $f$
  select public.zella_contact_key(p_business_id, (select case when length(x) = 10 then '1' || x else coalesce(nullif(x, ''), trim(p_phone)) end
                                                     from regexp_replace(coalesce(p_phone, ''), '\D', '', 'g') x))
$f$;
-- a text at most 1600 characters, its stop line never cut (CodeAnt P2 on #727). A longer text keeps its last exact line
-- (English or Spanish, D-250) whole, wherever it sits: before a footer line, mid line or mid text. The line is moved to
-- the end and the rest is shortened before it, marked with three dots (plain "...", never the one character ellipsis,
-- which is outside the GSM alphabet and would make the whole text the costlier encoding, CST-1). A booking's
-- confirmation code sentence just before it (zella_code_sentence, placed there by zella_prepare_sms) moves with it: the
-- code is how a caller proves the booking (zella_caller_verification). A longer text without the line is cut at 1600 as
-- before
create or replace function public.zella_sms_fit(p_body text) returns text
language plpgsql immutable set search_path = '' as $f$
declare
  v_pos integer; v_instr text; v_before text; v_code text := ''; v_keep text;
  v_en constant text := btrim(public.zella_sms_stop_line('en-US')); v_es constant text := btrim(public.zella_sms_stop_line('es-US'));
begin
  if p_body is null or length(p_body) <= 1600 then return p_body; end if;
  v_pos := public.zella_sms_stop_last(p_body);
  if v_pos is null then return left(p_body, 1600); end if;
  -- the exact line that starts there, whole
  v_instr := case when substr(p_body, v_pos, length(v_en)) = v_en then v_en else v_es end;
  v_before := rtrim(left(p_body, v_pos - 1), E' \t\r\n');
  if right(v_before, 33) ~* '^Your confirmation code is [A-HJKMNP-Z2-9]{6}\.' then
    v_code := right(v_before, 33) || ' ';
    v_before := rtrim(left(v_before, length(v_before) - 33), E' \t\r\n');
  end if;
  v_keep := ' ' || v_code || v_instr;
  -- a cut that lands on a line end leaves no stray CR or LF before the three dots (the coordinator on #727)
  return rtrim(left(v_before || substr(p_body, v_pos + length(v_instr)), 1597 - length(v_keep)), E'\r\n') || '...' || v_keep;
end $f$;
-- a booking's confirmation code sentence moved to sit right before the text's last exact line (D-250; CodeAnt P2 on
-- #727; zella_prepare_sms places it before the first literal " Reply STOP" only, else at the end, where the fit could
-- cut it). A text without a code sentence or without the line is returned as it is
create or replace function public.zella_sms_code_before_stop(p_body text) returns text
language plpgsql immutable set search_path = '' as $f$
declare v_code text; v_rest text; v_pos integer; v_pre text;
begin
  v_code := substring(p_body from 'Your confirmation code is [A-HJKMNP-Z2-9]{6}\.');
  if v_code is null then return p_body; end if;
  v_rest := regexp_replace(p_body, '\s*Your confirmation code is [A-HJKMNP-Z2-9]{6}\.', '');
  v_pos := public.zella_sms_stop_last(v_rest);
  if v_pos is null then return p_body; end if;
  -- right before the line, separated the way the line was: a line end stays a line end, a space a space (the
  -- coordinator on #727), then a space so the line follows the code sentence's full stop
  v_pre := left(v_rest, v_pos - 1);
  return case when v_pos = 1 then v_code || ' ' || v_rest
              else rtrim(v_pre, E' \t\r\n') || coalesce(substring(v_pre from '(\r\n|\n|\r)[ \t]*$'), ' ') || v_code || ' ' || substr(v_rest, v_pos) end;
end $f$;
-- the one placeholder checker for the send and the preview (CodeAnt P2 on #727; ARC-7): every complete unfilled token
-- by its name ("{{x}}" gives x), and every partial one as written: a "{{" with no "}}" after it, or a stray "}}" (the
-- fragment up to the next space). Empty when the text is fully filled
create or replace function public.zella_template_unfilled(p_text text) returns text[]
language sql immutable set search_path = '' as $f$
  select coalesce(array_agg(distinct x order by x), '{}')
    from (select m[1] as x from regexp_matches(coalesce(p_text, ''), '\{\{([^{}]*)\}\}', 'g') m
          union all
          select m[1] from regexp_matches(regexp_replace(coalesce(p_text, ''), '\{\{[^{}]*\}\}', ' ', 'g'), '(\{\{[^\s{}]*|[^\s{}]*\}\})', 'g') m) s
$f$;
-- the one way a text is finished for sending or preview (CodeAnt P2 on #727; ARC-7): rendered first (by the caller),
-- then a confirmation code sentence the caller added moved right before the exact line (D-250), then fitted to 1600
-- characters. Fitting after rendering means a placeholder is never cut in half
create or replace function public.zella_sms_finish(p_body text, p_code_added boolean) returns text
language sql immutable set search_path = '' as $f$
  select public.zella_sms_fit(case when p_code_added then public.zella_sms_code_before_stop(p_body) else p_body end)
$f$;
-- the outbound log is the last database step before the provider: a customer text without the exact line (English or
-- Spanish, D-250) is refused there (SMS_NEEDS_STOP; CodeAnt P2 on #727), whatever the caller. Its callers (the reminder, automation and
-- follow-up text workers) all send zella_prepare_sms's text, which always has the line, and send their own copy of it,
-- so the log refuses rather than adds: a logged text never differs from the one sent. Typed inbox replies (D-245's
-- once-a-day exception) and member alerts never come through here
create or replace function public.zella_sms_log_body(p_body text) returns text
language plpgsql immutable set search_path = '' as $f$
begin
  if not (public.zella_sms_has_stop_line(p_body, 'en-US') or public.zella_sms_has_stop_line(p_body, 'es-US')) then   -- either language's exact line
    raise exception 'SMS_NEEDS_STOP: a customer text is logged for sending only with the exact stop line';
  end if;
  return public.zella_sms_fit(p_body);
end $f$;
revoke all on function public.zella_sms_finish(text, boolean) from public, anon, authenticated, service_role;
revoke all on function public.zella_template_unfilled(text) from public, anon, authenticated, service_role;
revoke all on function public.zella_sms_log_body(text) from public, anon, authenticated, service_role;
revoke all on function public.zella_sms_stop_line_key(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.zella_sms_stop_last(text) from public, anon, authenticated, service_role;
revoke all on function public.zella_sms_stop_line_at(text, text) from public, anon, authenticated, service_role;
revoke all on function public.zella_sms_add_stop_line(text, text) from public, anon, authenticated, service_role;
revoke all on function public.zella_sms_code_before_stop(text) from public, anon, authenticated, service_role;
revoke all on function public.zella_sms_fit(text) from public, anon, authenticated, service_role;
revoke all on function public.zella_sms_has_stop_line(text, text) from public, anon, authenticated, service_role;
revoke all on function public.zella_sms_stop_line(text) from public, anon, authenticated, service_role;

-- the key a day row's message is checked against (TEN-5; coordinator's ruling on #727): sms_messages (business_id, id),
-- unique, so a day row can only name a message of its own business. id is the primary key, so no row can violate it.
-- Added here unless it is already there, recorded as created by this file so the rollback drops only its own. An
-- index of that name the owner built CONCURRENTLY first (docs/admin/DEPLOY_ORDER.md) is taken over (UNIQUE USING
-- INDEX), with no second build; one under that name that isn't exactly this key stops the file (VERSION_MISMATCH)
do $$
declare v_con text; v_idx regclass := to_regclass('public.sms_messages_business_id_id_key');
begin
  select pg_get_constraintdef(k.oid) into v_con from pg_constraint k
   where k.conrelid = 'public.sms_messages'::regclass and k.conname = 'sms_messages_business_id_id_key';
  if v_con is not null then
    if v_con <> 'UNIQUE (business_id, id)' then
      raise exception 'VERSION_MISMATCH: sms_messages_business_id_id_key is not UNIQUE (business_id, id)';
    end if;
    return;
  end if;
  if v_idx is not null then
    if not exists (select 1 from pg_index i where i.indexrelid = v_idx and i.indrelid = 'public.sms_messages'::regclass
                     and i.indisunique and i.indisvalid and i.indpred is null and i.indexprs is null
                     and pg_get_indexdef(i.indexrelid) = 'CREATE UNIQUE INDEX sms_messages_business_id_id_key ON public.sms_messages USING btree (business_id, id)') then
      raise exception 'VERSION_MISMATCH: an index sms_messages_business_id_id_key exists and is not a valid unique (business_id, id) index';
    end if;
    alter table public.sms_messages add constraint sms_messages_business_id_id_key unique using index sms_messages_business_id_id_key;
  else
    alter table public.sms_messages add constraint sms_messages_business_id_id_key unique (business_id, id);
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_sms_stop_line', 'created: constraint sms_messages_business_id_id_key', 'created by this migration', md5('created'))
  on conflict (migration, signature) do nothing;
end $$;

-- 4. the inbox's once-a-day record: one row per business, customer number and the business's local day
create table if not exists public.zella_sms_stop_line_days (
  business_id uuid not null,
  number_hash text not null,   -- keyed hash of the business id and the number (zella_contact_key): never the number itself
  local_day date not null,
  created_at timestamptz not null default now(),
  -- the reply that reserved the day; only that message releases it. Set right after the reply's text is queued, in the
  -- same transaction. Its foreign key includes business_id (TEN-5): a day row can only name its own business's message
  message_id uuid,
  -- when that reply reached sent or delivered (set by the release trigger): only a confirmed day lets a later reply
  -- that day go without the line (the coordinator's ruling on #727)
  confirmed_at timestamptz,
  constraint zella_sms_stop_line_days_pkey primary key (business_id, number_hash, local_day),
  constraint zella_sms_stop_line_days_business_fkey foreign key (business_id) references public.businesses (id) on delete cascade,
  constraint zella_sms_stop_line_days_message_fkey foreign key (business_id, message_id) references public.sms_messages (business_id, id) on delete cascade
);
create index if not exists zella_sms_stop_line_days_message_idx on public.zella_sms_stop_line_days (business_id, message_id);   -- DB-15
comment on table public.zella_sms_stop_line_days is
  'Zella Voice: the days a typed inbox reply carried the stop line, per business and hashed number (D-245); decides "once a day"; days older than two are purged on the next write. Server only.';
alter table public.zella_sms_stop_line_days enable row level security;
revoke all on public.zella_sms_stop_line_days from public, anon, authenticated, service_role;

-- a typed reply that carried the line and then didn't go out (failed, blocked, a dry run while texting is off, or any
-- status but queued, sent or delivered, so one added later fails safe) never reached the customer, so it doesn't count
-- for the day (CodeAnt P2 and senior review on #727): its day row is removed, through every path that sets the status,
-- and the next reply that day carries the line. Only the reply that reserved the day releases it (its message_id;
-- CodeAnt P2 on #727, ruling (a)): another reply that day, which carried the line itself and failed, never does. A text
-- that is later sent after all may mean a second line that day: the safe side. Matched by business and message only
create or replace function public.zella_sms_stop_line_release_trg() returns trigger
language plpgsql security definer set search_path = public as $f$
declare v_key text; v_day date;
begin
  if tg_op = 'UPDATE' and old.status is not distinct from new.status then return null; end if;
  if new.status in ('sent', 'delivered') then
    -- any inbox reply with the exact line that reached the customer confirms the day (CodeAnt P2 on #727; the
    -- coordinator's ruling): the business's day for that number, keyed the way the reply keys it (the reply's number
    -- is this message's to_number; its day, the business's local day it was queued). A missing row is added confirmed
    -- for this message; an unconfirmed row another reply reserved is taken over and confirmed; a confirmed row stays
    if not (public.zella_sms_has_stop_line(new.message_body, 'en-US') or public.zella_sms_has_stop_line(new.message_body, 'es-US')) then return null; end if;
    v_key := public.zella_sms_stop_line_key(new.business_id, new.to_number);
    if v_key is null then return null; end if;   -- no key configured (D-249): no day is recorded
    v_day := (new.created_at at time zone coalesce((select b.timezone from public.businesses b where b.id = new.business_id), 'America/New_York'))::date;
    insert into public.zella_sms_stop_line_days as d (business_id, number_hash, local_day, message_id, confirmed_at)
    values (new.business_id, v_key, v_day, new.id, now())
    on conflict (business_id, number_hash, local_day) do update set message_id = excluded.message_id, confirmed_at = excluded.confirmed_at
     where d.confirmed_at is null;
  elsif new.status <> 'queued' then
    -- any other status (failed, blocked, a dry run, one added later) releases only an unconfirmed row this message owns,
    -- matched by business and message alone: no key is read (a changed secret still releases it), and a confirmed day
    -- is never deleted
    delete from public.zella_sms_stop_line_days d
     where d.business_id = new.business_id and d.message_id = new.id and d.confirmed_at is null;
  end if;
  return null;
end $f$;
revoke all on function public.zella_sms_stop_line_release_trg() from public, anon, authenticated, service_role;
drop trigger if exists zella_sms_stop_line_release on public.sms_messages;
create trigger zella_sms_stop_line_release after insert or update of status on public.sms_messages
  for each row when (new.direction = 'outbound' and new.conversation_id is not null and new.status is distinct from 'queued')
  execute function public.zella_sms_stop_line_release_trg();

-- the failed payment stop's list (#676, D-124): this table is not guarded. An existing list must be #676's exactly
-- (columns, constraints, indexes, triggers; owner, grants, row security, comment, policies), as #705 checks it; any
-- other is refused (VERSION_MISMATCH), never adopted, and nothing changes.
do $$
declare t regclass := to_regclass('public.payment_stop_tables'); v_shape text; v_sec text; v_path text := current_setting('search_path');
begin
  if t is not null then
    perform set_config('search_path', 'public', true);   -- the definitions below print names the same way wherever it runs
    select md5(string_agg(x, ',' order by x)) into v_shape from (
      select a.attname || format_type(a.atttypid, a.atttypmod) || a.attnotnull || coalesce(pg_get_expr(d.adbin, d.adrelid), '') x
        from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
       where a.attrelid = t and a.attnum > 0 and not a.attisdropped
      union all select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = t
      union all select pg_get_indexdef(i.indexrelid) from pg_index i where i.indrelid = t
      union all select g.tgname::text from pg_trigger g where g.tgrelid = t and not g.tgisinternal) s;
    select md5((c.relowner = (select oid from pg_roles where rolname = current_user))::text || '|'
               || coalesce((select string_agg(case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end || ':'
                                              || a.privilege_type || ':' || a.is_grantable, ','
                                              order by case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end, a.privilege_type)
                              from aclexplode(c.relacl) a where a.grantee <> c.relowner), '') || '|' || c.relrowsecurity || '|' || c.relforcerowsecurity || '|'
               || coalesce(obj_description(c.oid, 'pg_class'), '') || '|'
               || coalesce((select string_agg(p.polname || p.polpermissive::text || p.polcmd::text || coalesce(pg_get_expr(p.polqual, p.polrelid), '')
                                              || coalesce(pg_get_expr(p.polwithcheck, p.polrelid), ''), ',' order by p.polname)
                              from pg_policy p where p.polrelid = c.oid), ''))
      into v_sec from pg_class c where c.oid = t;
    perform set_config('search_path', v_path, true);
    if v_shape is distinct from 'fea36dd1f7392465ef280286c2881aa3' or v_sec is distinct from 'a8887abf4ccbe74989681db0e78ede79' then
      raise exception 'VERSION_MISMATCH: a different payment_stop_tables already exists';
    end if;
  end if;
end $$;
-- whether this file makes the list or its row is recorded (an ownership marker in zella_function_archive, as for the
-- sms_messages key above), so its rollback removes only what this file made: a list or a matching row that was already
-- there is accepted and kept (CodeAnt P2 on #727; DB-4, NN-10)
do $$ begin
  if to_regclass('public.payment_stop_tables') is null then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_sms_stop_line', 'created: table payment_stop_tables', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  end if;
end $$;
create table if not exists public.payment_stop_tables (
  table_name text primary key,
  guarded boolean not null,
  why text not null
);
comment on table public.payment_stop_tables is
  'Zella Voice failed payment stop: every table with a business''s rows, guarded or not and why (sql/zella_payment_stop_writes.sql)';
alter table public.payment_stop_tables enable row level security;
revoke all on table public.payment_stop_tables from public, anon, authenticated, service_role;
grant select on table public.payment_stop_tables to service_role;
-- an existing row for this table must be this file's (CodeAnt P2 on #727, the sweep of every already applied branch):
-- kept as it is otherwise, it would be taken as this file's and removed by the rollback
do $$ begin
  if exists (select 1 from public.payment_stop_tables where table_name = 'zella_sms_stop_line_days'
               and (guarded, why) is distinct from (false, 'written by the server, or a record of another write')) then
    raise exception 'VERSION_MISMATCH: payment_stop_tables holds a different row for zella_sms_stop_line_days';
  end if;
end $$;
do $$ begin
  if not exists (select 1 from public.payment_stop_tables where table_name = 'zella_sms_stop_line_days') then
    insert into public.payment_stop_tables (table_name, guarded, why)
    values ('zella_sms_stop_line_days', false, 'written by the server, or a record of another write');
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_sms_stop_line', 'created: payment_stop_tables row zella_sms_stop_line_days', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  end if;
end $$;

-- 3. where every template text is read for sending: the line added when missing (exact replacement, archived first)
do $$
declare d text;
begin
  d := pg_get_functiondef('public.zella_resolve_template(uuid,text,text,text)'::regprocedure);
  if md5(d) = '0f6401234a05f724230482b58ac6b51f' then return; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_sms_stop_line', 'public.zella_resolve_template(uuid,text,text,text)', d, md5(d)) on conflict (migration, signature) do nothing;
  execute $r$CREATE OR REPLACE FUNCTION public.zella_resolve_template(p_business_id uuid, p_key text, p_channel text, p_locale text DEFAULT 'en-US'::text)
 RETURNS message_templates
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.message_templates;
begin
  select t.* into r from public.message_templates t
   join public.businesses b on b.id = p_business_id
   where t.key = p_key and t.channel = p_channel and t.status = 'active' and t.locale = coalesce(p_locale, 'en-US')
     and (t.business_id = p_business_id or (t.business_id is null and (t.industry_id = b.industry_id or t.industry_id is null)))
   order by (t.business_id is not null) desc, (t.industry_id is not null) desc, t.version desc
   limit 1;
  -- zella_sms_stop_line: every text says how to stop (D-245, COM-7); a template on file without the line gets it here,
  -- where every text is read for sending, in the template's language; the stored template is never rewritten
  if r.id is not null and r.channel = 'sms' and not public.zella_sms_has_stop_line(r.body, r.locale) then
    r.body := public.zella_sms_add_stop_line(r.body, r.locale);   -- its own sentence; fitted after rendering (zella_sms_finish)
  end if;
  return r;
end $function$
$r$;
  if md5(pg_get_functiondef('public.zella_resolve_template(uuid,text,text,text)'::regprocedure)) <> '0f6401234a05f724230482b58ac6b51f' then
    raise exception 'VERSION_MISMATCH: zella_resolve_template did not become this file''s version (%)', md5(pg_get_functiondef('public.zella_resolve_template(uuid,text,text,text)'::regprocedure));
  end if;
end $$;

-- 2 and 4. exact text edits, originals archived first; grants and owners are kept
do $$
declare r record; d text; v_new text; e record; n integer;
begin
  for r in select * from zella_sms_stop_versions loop
    d := pg_get_functiondef(r.sig::regprocedure);
    if md5(d) = any (r.tos) then continue; end if;
    v_new := d;
    for e in select value ->> 0 as old_text, value ->> 1 as new_text from jsonb_array_elements(r.edits) loop
      n := (length(v_new) - length(replace(v_new, e.old_text, ''))) / length(e.old_text);
      if n <> 1 then raise exception 'VERSION_MISMATCH: % does not hold the text this file edits exactly once', r.sig; end if;
      v_new := replace(v_new, e.old_text, e.new_text);
    end loop;
    if not md5(v_new) = r.tos[array_position(r.froms, md5(d))] then
      raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', r.sig, md5(v_new);
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_sms_stop_line', r.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute v_new;
  end loop;
end $$;
commit;
