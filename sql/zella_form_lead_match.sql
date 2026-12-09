-- Zella Voice: a website or Meta lead form never changes a customer on file because of a phone or email someone typed
-- (owner, 6 Dec 2026; #678's pattern; TEN-4, TEN-11, NN-6, NN-8, BIZ-2, COM-1, COM-14, PRV-6).
-- WHY: zella_capture_web_lead and zella_meta_capture_lead matched the typed phone or email to a customer and then wrote
--   onto that customer: a last-touch campaign, call, text and email opt-ins (consent lookups match by customer, phone or
--   email, so a newer typed opt-in could even outrank an earlier opt-out on the same number), and a new-lead callback
--   that would call them. Anyone who knows a customer's phone or email could do that.
-- WHAT:
--   1. zella_form_lead_review (new, server only): when a typed phone or email is on file (any customer of this business
--      with that phone or email), it makes a new lead for staff instead: the typed phone and email go only in its notes,
--      the duplicate review and the evidence, never its phone or email fields (main's call, as #678); a duplicate review
--      against each customer who has them (at most 10), with a task and a staff notification. The form's consent is kept
--      on the lead as evidence (metadata.form_consent, status 'pending'), never as a consent record (owner). The same
--      details on the same kind of form again within 10 minutes reuse that lead (a duplicate submission; the key and
--      the per-detail hashes include the form kind, as the retry rule does, so a newsletter signup and then a
--      callback request are two leads; CodeAnt P2 on #726). Nothing matched: it returns null and the
--      form works as before.
--      HELD (owner, D-254, 7 Dec 2026; CodeAnt P2 on #726), decided from the typed details whether or not anyone current
--      matches them, with the one consent rule (zella_form_detail_blocked): anyone with the typed phone or email has
--      do-not-contact, or the typed details are blocked on every channel the form would use (its consent channels, plus
--      calls when it would make a callback, which each form passes): a lead with none of the typed details, no review,
--      consent or callback, and a task for staff. A form that would use no channel is held only by do-not-contact. A
--      partial opt-out is not held: the review path above, or with nobody current on file the form as before minus
--      each blocked channel (item 2).
--   2. zella_capture_web_lead and zella_meta_capture_lead (exact text edits): they ask zella_form_lead_review first. A
--      matched submission records no consent and gets no automatic call, text or callback until staff link it or keep it
--      separate (owner); it is recorded against the new lead. With nobody current on file and nothing held, the form
--      works as before, but records no opt-in on a channel the typed details are blocked on and makes no callback when
--      calls are blocked, telling staff instead (owner, D-254; zella_form_detail_blocked), in the owner's words (D-255, one
--      sentence for both forms, zella_form_not_called_note: "This customer previously asked not to be called, so we
--      have not called them."). Two submissions with the same details at once are
--      serialized per business and typed detail (zella_form_submission_lock), so they make one lead and one duplicate.
--   3. Trigger zella_form_consent_confirm on duplicate_reviews: when a member who is staff or above in the business
--      (the review's resolver, never request input) resolves a form lead's review, its consent takes effect then, once,
--      under the business's authority (owner, D-243): merged, on the customer it was merged with (with the typed phone or
--      email); kept separate, on the lead alone, with no phone or email (so it can never opt in the number or email on
--      file, though an opt-out on the typed phone or email still blocks it); dismissed, nothing. Opt-out, the latest STOP
--      and do-not-contact still win (NN-8), and an opt-out wins a tie at the same moment (D-247). Everything within the
--      review's business. The consent's evidence and an audit record name who confirmed it, the review and the decision,
--      never the typed phone or email. The call the form asked for (D-244 amended): a system callback only after a
--      merge in an owner-only business; otherwise one staff task with a notification; nothing when an opt-out blocks it
--      (reason audited). A customer archived or gone since the match gets nothing (audited); a merge into an archived
--      candidate is refused (KEEP_ARCHIVED).
-- VERSION GUARD (DB-3; main's versions only, conduct 20): zella_capture_web_lead production's (9135680d), zella_meta_
--   capture_lead production's (aaa1ee96), each edited by exact text and checked against its result; the new function and
--   trigger absent or this file's. Anything else: VERSION_MISMATCH, nothing changes. Originals in zella_function_archive.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock, then lock_timeout 2s: it waits at
--   most 2 seconds for any lock (customers, the voice path, included; AI-12, REL-1), then stops, changing nothing;
--   retry at a quiet moment. Safe to run twice (DB-2).
-- INDEXES (backend review on #726; SCL-1, DB-15): three partial indexes on customers, only form leads holding the key in
--   each: customers_form_lead_key_idx (unique, the idempotency key), customers_form_lead_phone_key_idx and
--   customers_form_lead_email_key_idx (each typed detail's keyed hash), so zella_form_lead_release_keys finds every key
--   through its own index. An index this file builds blocks writes to customers while it builds, so on production they
--   are prebuilt first, CONCURRENTLY (no write is blocked), as their own owner-approved step (NN-4), in one psql
--   session, one statement at a time, outside a transaction. For each index: note whether it is there, build it if
--   not, and mark it as this change's (a comment) only if this step built it (one already there stays unmarked):
--   select set_config('zella.prebuild_customers_form_lead_key_idx', coalesce(to_regclass('public.customers_form_lead_key_idx')::oid::text, 'absent'), false);
--   create unique index concurrently if not exists customers_form_lead_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'key')) where ((metadata -> 'form_lead') ? 'key');
--   do $m$ begin if current_setting('zella.prebuild_customers_form_lead_key_idx', true) is null then raise exception 'PREBUILD_UNCHECKED: run the check before customers_form_lead_key_idx in this session first'; elsif current_setting('zella.prebuild_customers_form_lead_key_idx') <> 'absent' then raise notice 'customers_form_lead_key_idx was there before this step: not marked'; else comment on index public.customers_form_lead_key_idx is 'zella_form_lead_match'; end if; end $m$;
--   select set_config('zella.prebuild_customers_form_lead_phone_key_idx', coalesce(to_regclass('public.customers_form_lead_phone_key_idx')::oid::text, 'absent'), false);
--   create index concurrently if not exists customers_form_lead_phone_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'phone_key')) where ((metadata -> 'form_lead') ? 'phone_key');
--   do $m$ begin if current_setting('zella.prebuild_customers_form_lead_phone_key_idx', true) is null then raise exception 'PREBUILD_UNCHECKED: run the check before customers_form_lead_phone_key_idx in this session first'; elsif current_setting('zella.prebuild_customers_form_lead_phone_key_idx') <> 'absent' then raise notice 'customers_form_lead_phone_key_idx was there before this step: not marked'; else comment on index public.customers_form_lead_phone_key_idx is 'zella_form_lead_match'; end if; end $m$;
--   select set_config('zella.prebuild_customers_form_lead_email_key_idx', coalesce(to_regclass('public.customers_form_lead_email_key_idx')::oid::text, 'absent'), false);
--   create index concurrently if not exists customers_form_lead_email_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'email_key')) where ((metadata -> 'form_lead') ? 'email_key');
--   do $m$ begin if current_setting('zella.prebuild_customers_form_lead_email_key_idx', true) is null then raise exception 'PREBUILD_UNCHECKED: run the check before customers_form_lead_email_key_idx in this session first'; elsif current_setting('zella.prebuild_customers_form_lead_email_key_idx') <> 'absent' then raise notice 'customers_form_lead_email_key_idx was there before this step: not marked'; else comment on index public.customers_form_lead_email_key_idx is 'zella_form_lead_match'; end if; end $m$;
--   then check all three are valid (a failed concurrent build leaves an invalid index under the same name):
--   select indexrelid::regclass, indisvalid and indisready, obj_description(indexrelid, 'pg_class') from pg_index where indexrelid::regclass::text like 'customers_form_lead_%';
--   This file reuses each one only if its definition is exactly this file's (VERSION_MISMATCH otherwise) and it is
--   valid (INDEX_INVALID otherwise: drop it concurrently and build it again). One this file has to build itself
--   blocks writes to customers while the file waits for its lock (at most 2 seconds) and then while it builds the
--   index, until the file commits; the file marks it too. The rollback never drops an index: it runs first and
--   names the marked ones, and the owner then removes them with DROP INDEX CONCURRENTLY (its header). Never the
--   other way round: zella_form_lead_review's ON CONFLICT needs the key index while this file's functions are live. If the indexes were prebuilt but this file is not going to be applied (zella_form_lead_release_keys
--   absent), drop the marked ones the same way, one at a time:
--   drop index concurrently if exists public.customers_form_lead_key_idx;
--   drop index concurrently if exists public.customers_form_lead_phone_key_idx;
--   drop index concurrently if exists public.customers_form_lead_email_key_idx;
-- WHO CAN DO WHAT AFTER: unchanged; both capture functions stay service role only; the new functions are callable by
--   nobody but the database owner. The prebuild and drop steps above are the owner's, outside this file (NN-4).
-- NEEDS: sql/zella_contact_key.sql first, exactly (the form leads' key helper, owner D-249, identical in #727), and its
--   vault secret 'zella_contact_hash_key' entered by the owner; before the helper, VERSION_MISMATCH naming it. With no
--   secret, every form lead gets a random token and is never deduplicated (fails safe). On production, the index
--   prebuild above first (docs/admin/DEPLOY_ORDER.md step 1a), so this file builds no index itself.
-- KNOWN GAP (follow-up, owner): a form lead's keyed hashes are released when a later submission with the same details
--   comes after its 10-minute window, or when its review is merged (only a merge releases them on resolution); with
--   neither, they stay. No
--   database-scheduled purge touches leads, submissions or form data yet, so none is changed here.
-- VERIFY: tests/form_lead_match/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_form_lead_match_rollback.sql (exact: both functions back from the archive, the trigger
--   and the new functions dropped; leads, reviews and consents made meanwhile stay, they are the business's records).
--   The three indexes are not dropped by it: after it, the owner drops this change's marked indexes with DROP INDEX
--   CONCURRENTLY (its header, docs/admin/DEPLOY_ORDER.md step 3).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- sql/zella_merge_ledger.sql first (shared with #728, carried here byte for byte): zella_evidence_time, the merge ledger
-- and zella_merge_marker_time, exactly that file's. Every copy of the consent rule below reads a row's merge time only
-- through zella_merge_marker_time, so it counts only when the ledger confirms that merge (#728's ruling, ARC-7); with
-- #726 alone the ledger is empty, so no merge time counts, which is right: no merge has stamped one
do $$ begin
  if to_regprocedure('public.zella_evidence_time(jsonb,text)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_evidence_time(jsonb,text)'))) <> '4be8b3fa9720cedf95afbadd48ab86ee'
     or to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)'))) <> 'f4a0da9805b015bd84fa1830e4cd8f78'
     or to_regclass('public.zella_customer_merges') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_merge_ledger.sql first';
  end if;
end $$;


-- production's customers table, the voice path: wait at most 2 seconds for a lock on it, then stop, changing nothing
-- (AI-12, REL-1, NN-4); retry at a quiet moment
set local lock_timeout = '2s';

create temp table zella_form_lead_versions (sig text primary key, froms text[] not null, tos text[] not null, edits jsonb not null) on commit drop;
insert into zella_form_lead_versions values
  ('public.zella_capture_web_lead(text,text,text,text,text,text,jsonb,boolean,text,text,text,text)',
   array['9135680d4ed9bf46b4651320caf7b106'], array['fcef86b7365a5f4ee87bd87774331211'],
   jsonb_build_array(
     jsonb_build_array($w0$  v_digits text;
begin$w0$, $x0$  v_digits text; v_review jsonb;   -- zella_form_lead_match: a typed phone or email already on file
begin$x0$),
     jsonb_build_array($w1$    select m.customer_id into v_cust from public.zella_match_customer(f.business_id, v_phone, v_email) m where m.certainty = 'exact' limit 1;
    if v_cust is null then$w1$, $x1$    -- zella_form_lead_match (owner, 6 Dec 2026): a phone or email already on file never changes that customer; a new lead
    -- for staff to review, with the form's consent kept as evidence only, and no automatic contact
    -- the same details again within 10 minutes are a retry of that submission, whatever it became: a duplicate, no new
    -- lead, review or callback (CodeAnt P2 on #726; one rule for both forms, zella_form_recent_submission). Two at once
    -- are serialized first, so the second sees the first's lead (zella_form_submission_lock, held to commit)
    perform public.zella_form_submission_lock(f.business_id, v_digits, v_email);
    v_cust := public.zella_form_recent_submission(f.business_id, v_kind, v_digits, v_email);
    if v_cust is not null then
      insert into public.lead_submissions (business_id, form_id, kind, channel, status, customer_id, source) values (f.business_id, f.id, v_kind, v_channel, 'duplicate', v_cust, v_src);
      return jsonb_build_object('ok', true, 'message', v_ack);
    end if;
    v_review := public.zella_form_lead_review(f.business_id, v_kind, v_channel, v_name, v_phone, v_email, 'Website visitor', 'Website form',
      (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
         select jsonb_build_object('channel', 'email', 'purpose', 'marketing') x where (v_kind = 'newsletter_signup' or p_marketing_consent) and v_email is not null
         union all select jsonb_build_object('channel', 'sms', 'purpose', 'marketing') where p_marketing_consent and v_digits is not null) y),
      jsonb_build_object('form_id', f.id, 'origin', left(p_origin, 200), 'kind', v_kind, 'at', now()),
      v_kind <> 'newsletter_signup' and v_digits is not null);   -- the form makes a callback (D-254)
    if v_review is not null then
      v_cust := (v_review ->> 'customer_id')::uuid;
      if (v_review ->> 'duplicate')::boolean then
        insert into public.lead_submissions (business_id, form_id, kind, channel, status, customer_id, source) values (f.business_id, f.id, v_kind, v_channel, 'duplicate', v_cust, v_src);
        return jsonb_build_object('ok', true, 'message', v_ack);
      end if;
    else   -- nothing current on file, an archived match included: always a new customer; no matcher is asked (CodeAnt P1 on #726)$x1$),
     jsonb_build_array($w4$      returning id into v_cust;
    else
      update public.customers set
          metadata = jsonb_set(coalesce(metadata, '{}'::jsonb), '{attribution,last_touch}', v_src || jsonb_build_object('channel', v_channel, 'at', now()), true),
          updated_at = now()   -- the visitor's wording stays on the submission and callback, not on the customer
        where id = v_cust;
      if exists (select 1 from public.lead_submissions s where s.customer_id = v_cust and s.kind = v_kind and s.status = 'accepted' and s.created_at > now() - interval '10 minutes') then
        insert into public.lead_submissions (business_id, form_id, kind, channel, status, customer_id, source) values (f.business_id, f.id, v_kind, v_channel, 'duplicate', v_cust, v_src);
        return jsonb_build_object('ok', true, 'message', v_ack);
      end if;
    end if;$w4$, $x4$      returning id into v_cust;
    end if;$x4$),
     jsonb_build_array($w2$    if v_kind = 'newsletter_signup' or p_marketing_consent then
      if v_email is not null then$w2$,
                       $x2$    if (v_kind = 'newsletter_signup' or p_marketing_consent) and v_review is null then
      -- zella_form_lead_match (owner, D-254): a channel the typed phone or email is blocked on (the one consent rule,
      -- zella_form_detail_blocked) gets no opt-in; the other channels go ahead (NN-8)
      if v_email is not null and not public.zella_form_detail_blocked(f.business_id, 'email', 'marketing', v_digits, v_email) then$x2$),
     jsonb_build_array($w6$      if v_digits is not null and p_marketing_consent then$w6$,
                       $x6$      if v_digits is not null and p_marketing_consent and not public.zella_form_detail_blocked(f.business_id, 'sms', 'marketing', v_digits, v_email) then$x6$),
     jsonb_build_array($w3$    if v_kind <> 'newsletter_signup' then
      if v_digits is not null then$w3$, $x3$    if v_kind <> 'newsletter_signup' and v_review is null then
      -- zella_form_lead_match (owner, D-254): no callback when the typed phone or email is blocked for calls
      if v_digits is not null and not public.zella_form_detail_blocked(f.business_id, 'call', 'transactional', v_digits, v_email) then$x3$),
     jsonb_build_array($w5$        perform public.zella_notify(f.business_id, 'website_lead', 'New website enquiry', v_summary || ' (email only: ' || v_email || ')', case when v_urgent then 'urgent' else 'info' end, 'customers', v_cust);
      end if;
    end if;$w5$, $x5$        -- a callback skipped because calls are blocked: the owner's sentence, shared with the Meta form (D-255; ARC-7, BRD-4)
        perform public.zella_notify(f.business_id, 'website_lead', 'New website enquiry',
          case when v_digits is not null then public.zella_form_not_called_note(v_summary) else v_summary || ' (email only: ' || v_email || ')' end, case when v_urgent then 'urgent' else 'info' end, 'customers', v_cust);
      end if;
    elsif v_kind <> 'newsletter_signup' and v_digits is not null and not coalesce((v_review ->> 'held')::boolean, false) then
      -- zella_form_lead_match: the callback the form would have made, held on the lead for its review (owner, D-244);
      -- never on a held lead, which keeps no contact details (CodeAnt P3 on #726). The typed email is kept with it, only
      -- for the call's opt-out check (CodeAnt P1 on #726)
      update public.customers set metadata = jsonb_set(metadata, '{form_lead,callback}', jsonb_build_object('phone', v_phone, 'email', v_email, 'reason', v_reason,
               'priority', case when v_urgent then 'high' else 'normal' end, 'summary', v_summary,
               'automation', case when v_reason = 'new_lead' then 'new_lead_callback' else 'missed_call_follow_up' end))
       where id = v_cust and business_id = f.business_id;
    end if;$x5$))),
  ('public.zella_meta_capture_lead(uuid,jsonb,text)',
   array['aaa1ee963b439f35899042b924081109'], array['1e1ac3ac423ec7d23f6d561d454eccb6'],
   jsonb_build_array(
     jsonb_build_array($m0$  v_digits text; v_cust uuid;$m0$, $y0$  v_digits text; v_cust uuid; v_review jsonb;$y0$),
     jsonb_build_array($m1$  select m.customer_id into v_cust from public.zella_match_customer(e.business_id, v_phone, v_email) m where m.certainty = 'exact' limit 1;
  if v_cust is null then$m1$, $y1$  -- zella_form_lead_match (owner, 6 Dec 2026): a phone or email already on file never changes that customer; a new lead
  -- for staff to review, with the form's consent kept as evidence only, and no automatic contact
  -- the same details again within 10 minutes are a retry (CodeAnt P2 on #726; zella_form_recent_submission); two at
  -- once are serialized first, so the second sees the first's lead (zella_form_submission_lock, held to commit)
  perform public.zella_form_submission_lock(e.business_id, v_digits, v_email);
  v_cust := public.zella_form_recent_submission(e.business_id, 'social_lead', v_digits, v_email);
  if v_cust is not null then
    insert into public.lead_submissions (business_id, kind, channel, status, customer_id, source) values (e.business_id, 'social_lead', v_platform, 'duplicate', v_cust, v_src);
    update public.meta_events set status = 'done', last_error = null where id = p_event_id;
    return jsonb_build_object('result', 'duplicate', 'customer_id', v_cust, 'called', false);
  end if;
  v_review := public.zella_form_lead_review(e.business_id, 'social_lead', v_platform, coalesce(v_name, nullif(btrim(concat_ws(' ', v_first, v_last)), '')), v_phone, v_email,
    v_label || ' lead', v_label || ' lead form',
    (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
       select jsonb_build_object('channel', 'call', 'purpose', 'transactional') x where (v_consent or c.call_consent_confirmed) and v_digits is not null
       union all select jsonb_build_object('channel', 'sms', 'purpose', 'transactional') where (v_consent or c.call_consent_confirmed) and v_digits is not null
       union all select jsonb_build_object('channel', 'email', 'purpose', 'transactional') where (v_consent or c.call_consent_confirmed) and v_email is not null) y),
    jsonb_build_object('meta_lead', e.payload ->> 'leadgen_id', 'form_id', e.payload ->> 'form_id', 'at', now()),
    v_digits is not null and (v_consent or c.call_consent_confirmed));   -- the form makes a callback (D-254)
  if v_review is not null then
    v_cust := (v_review ->> 'customer_id')::uuid;
    if (v_review ->> 'duplicate')::boolean then   -- the same details again: recorded as a duplicate, the event done
      insert into public.lead_submissions (business_id, kind, channel, status, customer_id, source) values (e.business_id, 'social_lead', v_platform, 'duplicate', v_cust, v_src);
      update public.meta_events set status = 'done', last_error = null where id = p_event_id;
      return jsonb_build_object('result', 'duplicate', 'customer_id', v_cust, 'called', false);
    end if;
  else   -- nothing current on file, an archived match included: always a new customer; no matcher is asked (CodeAnt P1 on #726)$y1$),
     jsonb_build_array($m4$    returning id into v_cust;
  else
    update public.customers set metadata = jsonb_set(coalesce(metadata, '{}'::jsonb), '{attribution,last_touch}', v_src || jsonb_build_object('channel', v_platform, 'at', now()), true), updated_at = now() where id = v_cust;
  end if;$m4$, $y4$    returning id into v_cust;
  end if;$y4$),
     jsonb_build_array($m2$  v_ok := v_consent or c.call_consent_confirmed;$m2$,
                       $y2$  v_ok := (v_consent or c.call_consent_confirmed) and v_review is null;$y2$),
     -- zella_form_lead_match (owner, D-254): a channel the typed phone or email is blocked on (the one consent rule,
     -- zella_form_detail_blocked) gets no opt-in, and no callback when calls are blocked; the rest goes ahead (NN-8)
     jsonb_build_array($m5$      perform public.zella_record_consent(e.business_id, 'call', 'opted_in',$m5$,
                       $y5$      if not public.zella_form_detail_blocked(e.business_id, 'call', 'transactional', v_digits, v_email) then perform public.zella_record_consent(e.business_id, 'call', 'opted_in',$y5$),
     jsonb_build_array($m6$'transactional', null, jsonb_build_object('meta_lead', e.payload ->> 'leadgen_id'));
      perform public.zella_record_consent(e.business_id, 'sms', 'opted_in',$m6$,
                       $y6$'transactional', null, jsonb_build_object('meta_lead', e.payload ->> 'leadgen_id')); end if;
      if not public.zella_form_detail_blocked(e.business_id, 'sms', 'transactional', v_digits, v_email) then perform public.zella_record_consent(e.business_id, 'sms', 'opted_in',$y6$),
     jsonb_build_array($m7$'transactional', null, jsonb_build_object('meta_lead', e.payload ->> 'leadgen_id'));
    end if;
    if v_email is not null then
      perform public.zella_record_consent(e.business_id, 'email', 'opted_in',$m7$,
                       $y7$'transactional', null, jsonb_build_object('meta_lead', e.payload ->> 'leadgen_id')); end if;
    end if;
    if v_email is not null and not public.zella_form_detail_blocked(e.business_id, 'email', 'transactional', v_digits, v_email) then
      perform public.zella_record_consent(e.business_id, 'email', 'opted_in',$y7$),
     jsonb_build_array($m8$  if v_digits is not null and v_ok then$m8$,
                       $y8$  if v_digits is not null and v_ok and not public.zella_form_detail_blocked(e.business_id, 'call', 'transactional', v_digits, v_email) then$y8$),
     -- a callback skipped because calls are blocked: the owner's sentence, shared with the website form (D-255; ARC-7, BRD-4)
     jsonb_build_array($m9$      v_summary || case when v_digits is not null and not v_ok then ' (not called: the form has no consent to be contacted)' when v_digits is null then ' (email only: ' || v_email || ')' else '' end,$m9$,
                       $y9$      case when v_digits is not null and not v_ok then v_summary || ' (not called: the form has no consent to be contacted)' when v_digits is null then v_summary || ' (email only: ' || v_email || ')'
           else public.zella_form_not_called_note(v_summary) end,$y9$),
     jsonb_build_array($m3$    v_cb := public.zella_create_callback(e.business_id, v_phone, 'new_lead', 'normal', v_summary, null, v_cust, null, null, 'system', 'new_lead_callback');
  else$m3$, $y3$    v_cb := public.zella_create_callback(e.business_id, v_phone, 'new_lead', 'normal', v_summary, null, v_cust, null, null, 'system', 'new_lead_callback');
  elsif v_review is not null and v_digits is not null and (v_consent or c.call_consent_confirmed) and not coalesce((v_review ->> 'held')::boolean, false) then
    -- zella_form_lead_match: the callback the form would have made, held on the lead for its review (owner, D-244);
    -- never on a held lead, which keeps no contact details (CodeAnt P3 on #726). The typed email is kept with it, only
    -- for the call's opt-out check (CodeAnt P1 on #726)
    update public.customers set metadata = jsonb_set(metadata, '{form_lead,callback}', jsonb_build_object('phone', v_phone, 'email', v_email, 'reason', 'new_lead',
             'priority', 'normal', 'summary', v_summary, 'automation', 'new_lead_callback'))
     where id = v_cust and business_id = e.business_id;
  elsif v_review is null then   -- a lead under review: staff were told by zella_form_lead_review$y3$)));

-- the form leads' indexes on customers (DB-8, DB-15, SCL-1): the idempotency key (unique per business), and one per
-- typed detail's keyed hash, so zella_form_lead_release_keys finds each key through its own index, never a scan of
-- customers. Partial: only form leads holding that key are in each. name, the exact definition Postgres prints, and
-- the statement that builds it here when it is absent (the DEPLOY_ORDER prebuild step runs the same with CONCURRENTLY)
create temp table zella_form_lead_indexes (name text primary key, def text not null, ddl text not null) on commit drop;
insert into zella_form_lead_indexes values
  ('customers_form_lead_key_idx',
   'CREATE UNIQUE INDEX customers_form_lead_key_idx ON public.customers USING btree (business_id, (((metadata -> ''form_lead''::text) ->> ''key''::text))) WHERE ((metadata -> ''form_lead''::text) ? ''key''::text)',
   $i$create unique index customers_form_lead_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'key')) where ((metadata -> 'form_lead') ? 'key')$i$),
  ('customers_form_lead_phone_key_idx',
   'CREATE INDEX customers_form_lead_phone_key_idx ON public.customers USING btree (business_id, (((metadata -> ''form_lead''::text) ->> ''phone_key''::text))) WHERE ((metadata -> ''form_lead''::text) ? ''phone_key''::text)',
   $i$create index customers_form_lead_phone_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'phone_key')) where ((metadata -> 'form_lead') ? 'phone_key')$i$),
  ('customers_form_lead_email_key_idx',
   'CREATE INDEX customers_form_lead_email_key_idx ON public.customers USING btree (business_id, (((metadata -> ''form_lead''::text) ->> ''email_key''::text))) WHERE ((metadata -> ''form_lead''::text) ? ''email_key''::text)',
   $i$create index customers_form_lead_email_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'email_key')) where ((metadata -> 'form_lead') ? 'email_key')$i$);

do $$
declare r record; d text; ix record;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)') is null
     or to_regprocedure('public.zella_create_task(uuid,uuid,text,text,text,text,timestamp with time zone,uuid,text,uuid)') is null
     or to_regprocedure('public.zella_notify(uuid,text,text,text,text,text,uuid,uuid)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  -- the form leads' key helper (owner, D-249), exactly sql/zella_contact_key.sql's
  if to_regprocedure('public.zella_contact_key(uuid,text)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_contact_key(uuid,text)'))) <> '1672d9ff20360aff0a7a7c11d1418cfd' then
    raise exception 'VERSION_MISMATCH: apply sql/zella_contact_key.sql first (zella_contact_key is missing or not its version)';
  end if;
  for r in select * from zella_form_lead_versions loop
    if to_regprocedure(r.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', r.sig; end if;
    d := md5(pg_get_functiondef(r.sig::regprocedure));
    if not (d = any (r.froms) or d = any (r.tos)) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', r.sig, d;
    end if;
    if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_form_lead_match' and a.signature = r.sig
                 and (md5(a.definition) <> a.definition_md5 or not a.definition_md5 = any (r.froms))) then
      raise exception 'VERSION_MISMATCH: the archived % is not a definition this file was written for', r.sig;
    end if;
    if d = any (r.tos) and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_form_lead_match' and a.signature = r.sig) then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', r.sig;
    end if;
  end loop;
  if (to_regprocedure('public.zella_form_lead_review(uuid,text,text,text,text,text,text,text,jsonb,jsonb,boolean)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_form_lead_review(uuid,text,text,text,text,text,text,text,jsonb,jsonb,boolean)'))) <> 'c3b1e1507b49b7a25c7a68caab77aee7')
     or (to_regprocedure('public.zella_form_consent_confirm_trg()') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_form_consent_confirm_trg()'))) <> 'f548c944a80e63333b5d63f5079f0b8d')
     or exists (select 1 from pg_trigger where tgrelid = 'public.duplicate_reviews'::regclass and tgname = 'zella_form_consent_confirm'
                  and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_form_consent_confirm AFTER UPDATE OF status ON public.duplicate_reviews FOR EACH ROW EXECUTE FUNCTION zella_form_consent_confirm_trg()') then
    raise exception 'VERSION_MISMATCH: zella_form_lead_review or zella_form_consent_confirm is not this file''s';
  end if;
  if to_regprocedure('public.zella_form_recent_submission(uuid,text,text,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_form_recent_submission(uuid,text,text,text)'))) <> 'b491f19f60c1d391ee96016b99ca65e0' then
    raise exception 'VERSION_MISMATCH: zella_form_recent_submission is not this file''s';
  end if;
  if to_regprocedure('public.zella_form_lead_release_keys(uuid,uuid,text[])') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_form_lead_release_keys(uuid,uuid,text[])'))) <> 'd849b769a2e97d516e24c389f8dfd012' then
    raise exception 'VERSION_MISMATCH: zella_form_lead_release_keys is not this file''s';
  end if;
  if to_regprocedure('public.zella_form_submission_lock(uuid,text,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_form_submission_lock(uuid,text,text)'))) <> 'bc0ce0919ec19a03bbf49518c430bee8' then
    raise exception 'VERSION_MISMATCH: zella_form_submission_lock is not this file''s';
  end if;
  if to_regprocedure('public.zella_form_detail_blocked(uuid,text,text,text,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_form_detail_blocked(uuid,text,text,text,text)'))) <> '175907b4df951c63cdbdf522488a4908' then
    raise exception 'VERSION_MISMATCH: zella_form_detail_blocked is not this file''s';
  end if;
  if to_regprocedure('public.zella_form_not_called_note(text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_form_not_called_note(text)'))) <> 'e04d1dd87f5ad4f53736ee0bc6cf6531' then
    raise exception 'VERSION_MISMATCH: zella_form_not_called_note is not this file''s';
  end if;
  -- the form leads' three indexes: absent, or exactly this file's definition and valid (one prebuilt CONCURRENTLY by
  -- the owner-approved step in docs/admin/DEPLOY_ORDER.md is reused; a failed concurrent build leaves an invalid one)
  for ix in select * from zella_form_lead_indexes order by name loop
    if to_regclass('public.' || ix.name) is not null then
      if pg_get_indexdef(to_regclass('public.' || ix.name)) <> ix.def then
        raise exception 'VERSION_MISMATCH: % is not this file''s index', ix.name;
      end if;
      if not (select i.indisvalid and i.indisready from pg_index i where i.indexrelid = to_regclass('public.' || ix.name)) then
        raise exception 'INDEX_INVALID: % is not valid (a failed concurrent build): drop it concurrently and build it again (docs/admin/DEPLOY_ORDER.md). Nothing was changed.', ix.name;
      end if;
    end if;
  end loop;
end $$;

-- the three indexes: each one absent is built here, in this transaction (it blocks writes to customers while it builds
-- and until the file commits; the 2-second lock timeout above bounds only the wait for the lock), and marked as this
-- change's with a comment, like the DEPLOY_ORDER prebuild step's, so the rollback names them for the owner's
-- concurrent drop step after it. One already there (checked above: exactly this definition, valid) is reused
-- as it is
do $$
declare ix record;
begin
  for ix in select * from zella_form_lead_indexes order by name loop
    if to_regclass('public.' || ix.name) is null then
      execute ix.ddl;
      execute format('comment on index public.%I is %L', ix.name, 'zella_form_lead_match');
    end if;
  end loop;
end $$;

-- a form submission repeating one accepted in the last 10 minutes, in this business, for this kind of form, with the
-- same phone or email: a retry. One rule for the website and Meta forms, run before any customer match, inside the
-- per-detail locks (zella_form_submission_lock; CodeAnt P2 on #726). Matched on the customer it made or matched (its
-- phone or email), or, for a review or held lead (which keeps no phone or email), on its keyed hash of either detail
-- (zella_contact_key, owner D-249; CodeAnt P2 on #726). With no key secret there is no hash and no such match (fails
-- safe: a second lead, never a wrong one). The keyed hashes include the kind, as zella_form_lead_review writes them
create or replace function public.zella_form_recent_submission(p_business_id uuid, p_kind text, p_digits text, p_email text)
returns uuid
language sql stable security definer set search_path = '' as $f$
  with k as (
    select case when nullif(btrim(p_digits), '') is not null then public.zella_contact_key(p_business_id, 'phone:' || coalesce(p_kind, '') || ':' || btrim(p_digits)) end as phone_key,
           case when nullif(btrim(p_email), '') is not null then public.zella_contact_key(p_business_id, 'email:' || coalesce(p_kind, '') || ':' || lower(btrim(p_email))) end as email_key)
  select s.customer_id from public.lead_submissions s
    join public.customers c on c.id = s.customer_id and c.business_id = s.business_id
    cross join k
   where s.business_id = p_business_id and s.kind = p_kind and s.status = 'accepted' and s.created_at > now() - interval '10 minutes'
     and ((p_digits is not null and public.zella_digits(c.phone) = p_digits) or (p_email is not null and lower(c.email) = p_email)
          or (k.phone_key is not null and (c.metadata -> 'form_lead') ->> 'phone_key' = k.phone_key)
          or (k.email_key is not null and (c.metadata -> 'form_lead') ->> 'email_key' = k.email_key))
   order by s.created_at desc limit 1
$f$;
revoke all on function public.zella_form_recent_submission(uuid, text, text, text) from public, anon, authenticated, service_role;

-- two submissions with the same details at once (CodeAnt P2 on #726): the recent-submission check is a read before a
-- write, so both could pass it and make two leads. It matches on either typed detail, so the lock is per detail: one
-- transaction-scoped advisory lock for the typed phone, then one for the typed email (always in that order, so two
-- submissions never deadlock), taken before that check and held to commit, through lead creation, by the website and
-- Meta forms alike. Each key is a hash of the business id, the kind of detail and its normalized value, used only as
-- a lock key and never stored. Other businesses, and other details, never wait on it
create or replace function public.zella_form_submission_lock(p_business_id uuid, p_digits text, p_email text)
returns void
language plpgsql volatile security definer set search_path = '' as $f$
begin
  if nullif(btrim(p_digits), '') is not null then
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_form_submission|' || p_business_id::text || '|phone|' || btrim(p_digits), 0));
  end if;
  if nullif(btrim(p_email), '') is not null then
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_form_submission|' || p_business_id::text || '|email|' || lower(btrim(p_email)), 0));
  end if;
end $f$;
revoke all on function public.zella_form_submission_lock(uuid, text, text) from public, anon, authenticated, service_role;

-- the one test of whether a typed phone or email may be contacted on a channel (NN-8; CodeAnt P1 on #726): blocked when
-- any customer of this business with it (current or archived) asked not to be contacted on that channel, or the latest
-- consent for that channel and purpose on the detail itself or on any such customer is an opt-out (an opt-out wins a
-- tie at the same moment: D-247, NN-8; an opt-in dated in the future waits for its time while an opt-out always
-- counts: owner ruling on #728, option c; an opt-in a customer merge brought in dated after that merge never counts:
-- option B; every latest-consent lookup in this file reads that way). Within the business
create or replace function public.zella_form_detail_blocked(p_business_id uuid, p_channel text, p_purpose text, p_digits text, p_email text)
returns boolean
language sql stable security definer set search_path = '' as $f$
  with holders as (
    select c.id, c.do_not_contact, c.do_not_sms, c.do_not_call, c.do_not_email from public.customers c
     where c.business_id = p_business_id
       -- found by either typed detail, whatever the channel: a customer matched by email who said don't call blocks
       -- the typed phone's call too (CodeAnt P1 on #726)
       and ((p_digits is not null and public.zella_digits(c.phone) = p_digits)
            or (p_email is not null and lower(c.email) = p_email)))
  select exists (select 1 from holders h where coalesce(h.do_not_contact, false)
                   or (p_channel = 'sms' and coalesce(h.do_not_sms, false)) or (p_channel = 'call' and coalesce(h.do_not_call, false))
                   or (p_channel = 'email' and coalesce(h.do_not_email, false)))
      or coalesce((select k.status = 'opted_out' from public.contact_consents k
                    where k.business_id = p_business_id and k.channel = p_channel and k.purpose = p_purpose
                      and ((p_digits is not null and k.phone_digits = p_digits)
                           or (p_email is not null and k.email_lower = p_email)
                           or k.customer_id in (select h.id from holders h))
                      and (k.status = 'opted_out' or (k.recorded_at <= clock_timestamp() and not coalesce(k.recorded_at > public.zella_merge_marker_time(k.business_id, k.evidence), false)))   -- a future-dated opt-in waits for its time
                    order by k.recorded_at desc, (k.status = 'opted_out') desc limit 1), false)
$f$;
revoke all on function public.zella_form_detail_blocked(uuid, text, text, text, text) from public, anon, authenticated, service_role;

-- the staff note when a form's callback is skipped because calls are blocked (owner, D-255, 7 Dec 2026; matches D-248's
-- style): the enquiry's summary, then the owner's sentence as its own sentence. One place for both forms (ARC-7, BRD-4).
-- Server only
create or replace function public.zella_form_not_called_note(p_summary text)
returns text
language sql immutable set search_path = '' as $f$
  select case when nullif(pg_catalog.btrim(p_summary), '') is null then ''
              when pg_catalog.rtrim(p_summary) ~ '[.!?]$' then pg_catalog.rtrim(p_summary) || ' '
              else pg_catalog.rtrim(p_summary) || '. ' end
         || 'This customer previously asked not to be called, so we have not called them.'
$f$;
revoke all on function public.zella_form_not_called_note(text) from public, anon, authenticated, service_role;

-- a form lead keeps its keyed hashes (key, phone_key, email_key) only while they are needed (PRV-1, D-248): one release
-- step for all three (ARC-7). Given p_lead, that lead's, at once (its review was merged). Given p_keys,
-- every lead of the business past its 10-minute window that holds any of them (a later submission with the same
-- details). Server only. Not yet done: a lead with no later submission keeps its hashes until one comes; there is no
-- database-scheduled purge of leads, submissions or form data to clear expired ones in, and this file adds none
-- (a follow-up, ARC-5)
create or replace function public.zella_form_lead_release_keys(p_business_id uuid, p_lead uuid, p_keys text[])
returns void
language sql volatile security definer set search_path = '' as $f$
  -- each key is looked up through its own index (customers_form_lead_key_idx, _phone_key_idx, _email_key_idx; SCL-1,
  -- DB-15): one branch per key, each naming its index's condition, never one scan with the keys ORed together. The
  -- leads found are locked in id order, so two releases at once never deadlock, then their keys are removed
  with hit as (
    select p_lead as id where p_lead is not null
    union
    select x.id from public.customers x
     where p_lead is null and x.business_id = p_business_id and (x.metadata -> 'form_lead') ? 'key'
       and (x.metadata -> 'form_lead') ->> 'key' = any (p_keys) and x.created_at <= now() - interval '10 minutes'
    union
    select x.id from public.customers x
     where p_lead is null and x.business_id = p_business_id and (x.metadata -> 'form_lead') ? 'phone_key'
       and (x.metadata -> 'form_lead') ->> 'phone_key' = any (p_keys) and x.created_at <= now() - interval '10 minutes'
    union
    select x.id from public.customers x
     where p_lead is null and x.business_id = p_business_id and (x.metadata -> 'form_lead') ? 'email_key'
       and (x.metadata -> 'form_lead') ->> 'email_key' = any (p_keys) and x.created_at <= now() - interval '10 minutes'
  ), locked as (
    select c.id from public.customers c join hit h on h.id = c.id
     where c.business_id = p_business_id and (c.metadata -> 'form_lead') ?| array['key', 'phone_key', 'email_key']
     order by c.id for update of c
  )
  update public.customers c set metadata = jsonb_set(c.metadata, '{form_lead}', (c.metadata -> 'form_lead') - 'key' - 'phone_key' - 'email_key')
    from locked l
   where c.id = l.id and c.business_id = p_business_id and (c.metadata -> 'form_lead') ?| array['key', 'phone_key', 'email_key'];
$f$;
revoke all on function public.zella_form_lead_release_keys(uuid, uuid, text[]) from public, anon, authenticated, service_role;

-- 1. a submission whose typed phone or email is on file, or that can't be acted on at all: a new lead for staff, never a
--    change to that customer. p_consent: the consent channels the form asks for; p_callback: the form would make a
--    callback (so it uses calls too)
create or replace function public.zella_form_lead_review(p_business_id uuid, p_kind text, p_source text, p_name text, p_phone text, p_email text,
  p_default_name text, p_label text, p_consent jsonb, p_evidence jsonb, p_callback boolean)
returns jsonb
language plpgsql volatile security definer set search_path = '' as $f$
declare
  v_digits text := public.zella_digits(p_phone);
  v_email text := lower(nullif(btrim(coalesce(p_email, '')), ''));
  v_new uuid; v_first text; v_last text; v_given text; v_held boolean := false; v_key text; v_phone_key text; v_email_key text;
  v_channels jsonb;
begin
  -- held (owner, D-254; CodeAnt P2 on #726), decided from the typed details whether or not anyone current matches them,
  -- with the one consent rule (zella_form_detail_blocked per channel and purpose; NN-8, ARC-7): anyone with the typed
  -- phone or email (archived included) has do-not-contact, or the typed details are blocked on EVERY channel the form
  -- would use (its consent channels, plus calls when it would make a callback). A form that would use no channel is
  -- held only by do-not-contact. A held lead keeps none of the typed details and gets no review, consent or callback.
  -- A partial opt-out is not held: the review path below when someone current matches (each blocked channel skipped
  -- at confirmation, D-243, and the call gate), otherwise the form works as before and skips each blocked channel
  -- itself (the capture functions, the same rule)
  v_channels := coalesce(p_consent, '[]'::jsonb)
    || case when coalesce(p_callback, false) then jsonb_build_array(jsonb_build_object('channel', 'call', 'purpose', 'transactional')) else '[]'::jsonb end;
  v_held := exists (select 1 from public.customers c where c.business_id = p_business_id and coalesce(c.do_not_contact, false)
                      and ((v_digits is not null and public.zella_digits(c.phone) = v_digits) or (v_email is not null and lower(c.email) = v_email)))
    or (jsonb_array_length(v_channels) > 0
        and not exists (select 1 from jsonb_array_elements(v_channels) ch
                         where not public.zella_form_detail_blocked(p_business_id, ch ->> 'channel', ch ->> 'purpose', v_digits, v_email)));
  -- not held, and no customer on file (not archived: staff can't merge into an archived record) with the typed phone
  -- or email: the form works as before
  if not v_held and not exists (select 1 from public.customers c where c.business_id = p_business_id and c.status is distinct from 'archived'
                                  and ((v_digits is not null and public.zella_digits(c.phone) = v_digits) or (v_email is not null and lower(c.email) = v_email))) then
    return null;
  end if;
  -- the same details again within 10 minutes are a duplicate of the lead the first made, whatever became of its review:
  -- the lead carries an idempotency key (a keyed hash of the normalized phone and email, below), unique per business
  -- (customers_form_lead_key_idx; DB-8). A key older than 10 minutes is released first, so a later submission makes
  -- a lead of its own; the insert below claims the key, and a concurrent one waits for it and reuses that lead
  -- the key is a keyed HMAC of the normalized phone and email (zella_contact_key, its secret only in the vault; owner,
  -- D-249): the same details in the same business give the same key, another business a different one, and it can't
  -- be reversed by guessing numbers. Never the number itself, never an unkeyed hash. With no secret it is NULL: the
  -- lead gets a random token instead, so it is never deduplicated (it fails safe: a second lead, never a merged one)
  -- the key, like the retry rule, is per kind of form (p_kind; CodeAnt P2 on #726): a newsletter signup and then a
  -- callback request with the same details are two submissions, two leads, and the callback is acted on
  v_key := coalesce(public.zella_contact_key(p_business_id, coalesce(p_kind, '') || '|' || coalesce(v_digits, '') || '|' || coalesce(v_email, '')), encode(extensions.gen_random_bytes(32), 'hex'));
  -- one keyed hash per typed detail and kind, so a retry of the same kind with only the phone or only the email the
  -- same is found (zella_form_recent_submission computes them the same way; CodeAnt P2 on #726); with no secret,
  -- random tokens that match nothing
  v_phone_key := case when v_digits is not null then coalesce(public.zella_contact_key(p_business_id, 'phone:' || coalesce(p_kind, '') || ':' || v_digits), encode(extensions.gen_random_bytes(32), 'hex')) end;
  v_email_key := case when v_email is not null then coalesce(public.zella_contact_key(p_business_id, 'email:' || coalesce(p_kind, '') || ':' || v_email), encode(extensions.gen_random_bytes(32), 'hex')) end;
  -- leads past their 10-minute window with any of these keys give them up (zella_form_lead_release_keys)
  perform public.zella_form_lead_release_keys(p_business_id, null, array_remove(array[v_key, v_phone_key, v_email_key], null));

  v_first := nullif(split_part(btrim(coalesce(p_name, '')), ' ', 1), '');
  v_last := nullif(btrim(substr(btrim(coalesce(p_name, '')), length(coalesce(v_first, '')) + 1)), '');
  -- the notes' words are the owner's (D-248), exactly
  v_given := coalesce(' Phone provided: ' || left(btrim(p_phone), 40) || '.', '') || coalesce(' Email provided: ' || left(v_email, 254) || '.', '');
  -- the typed phone and email only in the notes and the evidence, never the lead's phone or email (as #678), so the
  -- customer whose they are still matches alone and is never contacted because of this form
  insert into public.customers (business_id, first_name, last_name, status, source, lead_stage, notes, metadata)
  values (p_business_id, left(coalesce(v_first, p_default_name), 80), left(v_last, 80), 'active', p_source, 'new',
          p_label || '.' || case when v_held then '' else v_given end || case when v_held
            then ' This person previously asked not to be contacted. Please review before contacting them.'
            else ' This may be an existing customer. Please see the duplicate review.' end,
          -- a held lead keeps none of the typed details: not in its notes, metadata or a callback (owner, D-248: "saved
          -- the lead without their contact details"; CodeAnt P3 on #726). No lead keeps the raw typed phone or email in
          -- its form_lead metadata: nothing reads them there (PRV-1, D-248; CodeAnt P2 on #726). A review lead keeps them
          -- only where a rule needs them: its notes, the duplicate review, the pending form consent and the held callback
          jsonb_build_object('form_lead', jsonb_build_object('at', now(), 'held', v_held, 'key', v_key,
                                                             'phone_key', v_phone_key, 'email_key', v_email_key))
          || case when jsonb_array_length(coalesce(p_consent, '[]'::jsonb)) > 0 and not v_held then   -- a held lead keeps none
               jsonb_build_object('form_consent', jsonb_build_object('status', 'pending', 'channels', p_consent, 'phone', left(btrim(p_phone), 40),
                                  'email', v_email, 'evidence', coalesce(p_evidence, '{}'::jsonb)))
             else '{}'::jsonb end)
  on conflict (business_id, ((metadata -> 'form_lead') ->> 'key')) where ((metadata -> 'form_lead') ? 'key') do nothing
  returning id into v_new;
  if v_new is null then   -- another submission with the same details holds the key: its lead, as a duplicate
    -- (if staff since merged that lead into a customer, the customer it became)
    select coalesce((select m.id from public.customers m where m.id = (c.metadata ->> 'merged_into')::uuid and m.business_id = p_business_id), c.id)
      into v_new from public.customers c
     where c.business_id = p_business_id and (c.metadata -> 'form_lead') ? 'key' and (c.metadata -> 'form_lead') ->> 'key' = v_key;
    return jsonb_build_object('customer_id', v_new, 'duplicate', true);
  end if;
  -- held: no review (D-254: nothing about this person may be acted on), a task for staff
  if v_held then
    perform public.zella_create_task(p_business_id, v_new, 'follow_up', 'Review before contacting: ' || coalesce(nullif(btrim(p_name), ''), 'a form lead'),
      'This person previously asked not to be contacted. We saved the lead without their contact details and have not reached out. Please review before contacting them.',
      'normal', now() + interval '1 day', null, 'automation', v_new);
    perform public.zella_notify(p_business_id, 'form_lead_review', 'New lead needs review',   -- the owner's words (D-248)
      p_label || ' previously asked not to be contacted. We have not reached out. Please review.', 'info', 'customers', v_new);
    return jsonb_build_object('customer_id', v_new, 'duplicate', false, 'held', true);
  end if;
  -- one review against each current customer who has the phone or email (at most 10, oldest first; never an archived
  -- record); the lead is its duplicate
  insert into public.duplicate_reviews (business_id, customer_id, incoming)
  select p_business_id, c.id, jsonb_build_object('duplicate_customer_id', v_new, 'first_name', v_first, 'last_name', v_last,
         'phone', left(btrim(p_phone), 40), 'email', v_email, 'source', p_label)
    from public.customers c
   where c.business_id = p_business_id and c.id <> v_new and c.status is distinct from 'archived'
     and ((v_digits is not null and public.zella_digits(c.phone) = v_digits) or (v_email is not null and lower(c.email) = v_email))
   order by c.created_at, c.id limit 10;
  perform public.zella_create_task(p_business_id, v_new, 'duplicate_review',
    'Possible duplicate: ' || coalesce(nullif(btrim(p_name), ''), 'a form lead'),
    'A new lead''s phone or email matches an existing customer. We saved it as a new contact and have not reached out. Please merge it, link it, or keep it separate.',
    'normal', now() + interval '1 day', null, 'automation', v_new);   -- the task names the lead, so its review closes it
  perform public.zella_notify(p_business_id, 'form_lead_review', 'New lead needs review',   -- the owner's words (D-248)
    p_label || '''s details match an existing customer. Please review before contacting them.', 'info', 'customers', v_new);
  return jsonb_build_object('customer_id', v_new, 'duplicate', false);
end $f$;
revoke all on function public.zella_form_lead_review(uuid, text, text, text, text, text, text, text, jsonb, jsonb, boolean) from public, anon, authenticated, service_role;

-- 3. the form's consent takes effect when a member confirms its review, once (owner, D-243): recorded under the
--    business's authority when the person who resolved it is staff or above in that business; opt-out, the latest STOP
--    and do-not-contact still win; everything within the review's business; an audit record names who confirmed it
create or replace function public.zella_form_consent_confirm_trg() returns trigger
language plpgsql security definer set search_path = '' as $f$
declare
  v_lead uuid; v_by uuid; l public.customers; t public.customers; ch jsonb; v_phone text; v_email text; v_latest text;
  v_done jsonb := '[]'::jsonb; v_skipped jsonb := '[]'::jsonb; v_why text; v_consent boolean; v_hold jsonb; v_cb uuid; v_cb_why text; v_final text; v_form text; v_closed jsonb;
begin
  if old.status <> 'open' or new.status = 'open' or not (new.incoming ? 'duplicate_customer_id') then return null; end if;
  -- only a form lead's review (the lead this file made, in this business)
  v_lead := (new.incoming ->> 'duplicate_customer_id')::uuid;
  select * into l from public.customers where id = v_lead and business_id = new.business_id for update;
  if l.id is null or not (l.metadata ? 'form_lead') then return null; end if;
  -- who resolves it: the review's resolver, or the signed-in member resolving it; never anything from the request. A
  -- member below staff (a viewer) can't resolve a form lead's review by any path (NOT_ALLOWED; CodeAnt P2 on #726). A
  -- server path with no person resolves it but applies nothing (below)
  v_by := coalesce(new.resolved_by, auth.uid());
  if v_by is not null and not exists (select 1 from public.business_members m where m.business_id = new.business_id and m.user_id = v_by
                                        and m.status = 'active' and m.role in ('owner', 'admin', 'manager', 'staff')) then
    -- only an active member who is staff or above resolves it: zella_resolve_duplicate is the one supported path and
    -- needs membership. A support resolution by a Zella Voice admin would be a new capability (TEN-6; a possible
    -- follow-up for the owner), so there is no admin branch here (CodeAnt P2 on #726)
    raise exception 'NOT_ALLOWED';
  end if;
  -- merged: the lead's keyed hashes are no longer needed (PRV-1; zella_form_lead_release_keys): a retry is found by
  -- the customer it became, which carries the details. Only the merge itself releases them (CodeAnt P2 on #726, owner
  -- ruling): a dismissed or kept-separate lead, or one review of several dismissed, keeps them through the lead's
  -- 10-minute window, so a retry still reuses the lead; after the window a later submission releases them as usual
  if new.status = 'merged' then
    perform public.zella_form_lead_release_keys(new.business_id, v_lead, null);
  end if;
  -- merged: the lead's other open reviews can't be merged any more, so they close with this one, audited (CodeAnt P2 on
  -- #726; #678 does the same in zella_resolve_duplicate, so it works in either order). Each closes through this trigger
  -- first, which may apply the consent and the call then; the lead is read again after, so they follow once
  if new.status = 'merged' then
    with closed as (
      update public.duplicate_reviews r set status = 'dismissed', resolved_by = coalesce(new.resolved_by, auth.uid()), resolved_at = now()
       where r.business_id = new.business_id and r.id <> new.id and r.status = 'open'
         and r.incoming ->> 'duplicate_customer_id' = new.incoming ->> 'duplicate_customer_id'
      returning r.id)
    select coalesce(jsonb_agg(closed.id), '[]'::jsonb) into v_closed from closed;
    if jsonb_array_length(v_closed) > 0 then
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
      values (new.business_id, coalesce(new.resolved_by, auth.uid()), 'review.closed_by_merge', 'duplicate_review', new.id,
              jsonb_build_object('lead', v_lead, 'closed', v_closed));
    end if;
    select * into l from public.customers where id = v_lead and business_id = new.business_id for update;
  end if;
  -- the review's task closes when it is merged, kept separate or dismissed (with or without #678's resolver change),
  -- once no other review of the lead is open (a number several customers share); within this business; idempotent
  update public.crm_tasks set status = 'done', completed_at = now()
   where business_id = new.business_id and kind = 'duplicate_review' and status = 'open' and entity_id = v_lead
     and not exists (select 1 from public.duplicate_reviews r where r.business_id = new.business_id and r.id <> new.id and r.status = 'open'
                       and r.incoming ->> 'duplicate_customer_id' = new.incoming ->> 'duplicate_customer_id');
  -- the form's consent and callback follow the lead's final outcome, once every review of it is resolved (CodeAnt P2 on
  -- #726): merged if any review merged it, else kept separate if any kept it, else nothing
  if v_by is null or exists (select 1 from public.duplicate_reviews r where r.business_id = new.business_id and r.id <> new.id and r.status = 'open'
                               and r.incoming ->> 'duplicate_customer_id' = new.incoming ->> 'duplicate_customer_id') then
    return null;
  end if;
  v_final := case
    when new.status = 'merged' or l.metadata ? 'merged_into'
      or exists (select 1 from public.duplicate_reviews r where r.business_id = new.business_id and r.status = 'merged'
                   and r.incoming ->> 'duplicate_customer_id' = new.incoming ->> 'duplicate_customer_id') then 'merged'
    when new.status = 'kept_separate'
      or exists (select 1 from public.duplicate_reviews r where r.business_id = new.business_id and r.status = 'kept_separate'
                   and r.incoming ->> 'duplicate_customer_id' = new.incoming ->> 'duplicate_customer_id') then 'kept_separate'
    else 'dismissed' end;
  if v_final = 'dismissed' then return null; end if;
  v_consent := l.metadata -> 'form_consent' ->> 'status' = 'pending';
  v_hold := case when not (l.metadata -> 'form_lead' ? 'callback_done') then l.metadata -> 'form_lead' -> 'callback' end;
  if not coalesce(v_consent, false) and v_hold is null then return null; end if;
  -- merged: the customer it now is (the one it was merged into, or itself if the other was merged into it), with the
  -- typed phone and email; kept separate: the lead alone, with no phone or email
  if v_final = 'merged' then
    select * into t from public.customers
     where id = coalesce((l.metadata ->> 'merged_into')::uuid, l.id) and business_id = new.business_id;
    v_phone := l.metadata -> 'form_consent' ->> 'phone'; v_email := l.metadata -> 'form_consent' ->> 'email';
  else
    t := l;
  end if;
  -- the customer it now is must still be current and in this business: one archived (or gone) since the match gets no
  -- consent, callback or task, and the reason is audited (CodeAnt P2 on #726; a merge INTO an archived candidate is
  -- refused before this, KEEP_ARCHIVED)
  if t.id is null or t.status = 'archived' then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (new.business_id, v_by, 'consent.form_confirmed', 'customer', l.id,
            jsonb_build_object('review', new.id, 'decision', v_final, 'lead', l.id, 'recorded', '[]'::jsonb,
                               'target_skipped', case when t.id is null then 'target_missing' else 'target_archived' end));
    return null;
  end if;
  if coalesce(v_consent, false) then
    for ch in select * from jsonb_array_elements(l.metadata -> 'form_consent' -> 'channels') loop
      v_why := null;
      -- opt-out always wins (NN-8): a do-not-contact flag, or a latest opt-out for this customer, number or email
      if coalesce(t.do_not_contact, false) or (ch ->> 'channel' = 'sms' and coalesce(t.do_not_sms, false))
         or (ch ->> 'channel' = 'call' and coalesce(t.do_not_call, false)) or (ch ->> 'channel' = 'email' and coalesce(t.do_not_email, false)) then
        v_why := 'do_not_contact';
      -- the typed detail itself, wherever in the business it asked not to be contacted (another or archived customer);
      -- the typed phone and email whether merged or kept separate (kept separate records neither, but is still blocked
      -- by them; CodeAnt P2 on #726)
      elsif public.zella_form_detail_blocked(new.business_id, ch ->> 'channel', ch ->> 'purpose',
              public.zella_digits(l.metadata -> 'form_consent' ->> 'phone'), l.metadata -> 'form_consent' ->> 'email') then
        v_why := 'blocked_detail';
      else
        -- the customer it lands on, read exactly as zella_can_contact reads a customer (its own rows and its own phone's
        -- and address's; an opt-out wins a tie): anything that has this customer opted out blocks the opt-in, whatever
        -- was typed (CodeAnt P1 on #726; the typed details are checked above). The same rule as zella_consent_latest
        -- in sql/zella_consent_tie_opt_out.sql (#728), which this should call once that is applied (ARC-7), including
        -- its date rule: an opt-in dated in the future waits for its time, an opt-out always counts (owner ruling on
        -- #728, option c), and an opt-in a merge brought in dated after that merge never counts (option B)
        select k.status into v_latest from public.contact_consents k
         where k.business_id = new.business_id and k.channel = ch ->> 'channel' and k.purpose = ch ->> 'purpose'
           and (k.customer_id = t.id
                or (public.zella_digits(t.phone) is not null and k.phone_digits = public.zella_digits(t.phone))
                or (t.email is not null and k.email_lower = lower(t.email)))
           and (k.status = 'opted_out' or (k.recorded_at <= clock_timestamp() and not coalesce(k.recorded_at > public.zella_merge_marker_time(k.business_id, k.evidence), false)))   -- a future-dated opt-in waits for its time
         order by k.recorded_at desc, (k.status = 'opted_out') desc limit 1;
        if v_latest = 'opted_out' then v_why := 'opted_out'; end if;
      end if;
      if v_why is not null then
        v_skipped := v_skipped || jsonb_build_object('channel', ch ->> 'channel', 'purpose', ch ->> 'purpose', 'reason', v_why);
        continue;
      end if;
      insert into public.contact_consents (business_id, customer_id, phone_digits, email_lower, channel, purpose, status, source, evidence, recorded_by)
      values (new.business_id, t.id, case when ch ->> 'channel' <> 'email' then public.zella_digits(v_phone) end,
              case when ch ->> 'channel' = 'email' then v_email end, ch ->> 'channel', ch ->> 'purpose', 'opted_in', 'web_form',
              coalesce(l.metadata -> 'form_consent' -> 'evidence', '{}'::jsonb)
                || jsonb_build_object('confirmed_review', new.id, 'confirmed_as', v_final, 'confirmed_by', v_by),
              v_by);
      v_done := v_done || jsonb_build_object('channel', ch ->> 'channel', 'purpose', ch ->> 'purpose');
    end loop;
    update public.customers set metadata = jsonb_set(metadata, '{form_consent}', (metadata -> 'form_consent')
             || jsonb_build_object('status', 'applied', 'applied_at', now(), 'review', new.id, 'as', v_final, 'confirmed_by', v_by))
     where id = l.id;
  end if;
  -- the follow-up (owner, D-244 amended): the call the form asked for, once per lead, only if every rule allows it: the
  -- business active, the person callable (do-not-contact, do-not-call, a latest opt-out on their number or the typed
  -- one; otherwise no call and no task, the reason audited). Then, on a confirmed merge when the owner is the business's
  -- only active member (from memberships now, never input), the system callback, under zella_create_callback's own
  -- rules (calling hours, its one live callback per customer and number); a business whose payment stop is on still gets
  -- the callback row, but the stop acts where calls are claimed. Otherwise (several members, or kept separate) staff
  -- call: one task on the customer or lead, with a notification, so the request never goes nowhere (AUT-4; CodeAnt P2
  -- on #726)
  if v_hold is not null then
    if not exists (select 1 from public.businesses b where b.id = new.business_id and b.is_active and b.suspended_at is null and b.cancelled_at is null) then
      v_cb_why := 'business_inactive';
    elsif not public.zella_can_contact(new.business_id, t.id, 'call', 'transactional')
       -- the customer read with this file's own rule (its own rows, phone and address; an opt-out wins a tie; a
       -- future-dated opt-in waits for its time; an opt-in a merge brought in dated after it never counts, #728 option
       -- B): zella_can_contact on main doesn't have the tie and date rules yet
       -- (#728 adds them), so it can't be the only gate (CodeAnt P1 on #726). Switch to zella_consent_latest with the rest
       or coalesce((select k.status = 'opted_out' from public.contact_consents k
                     where k.business_id = new.business_id and k.channel = 'call' and k.purpose = 'transactional'
                       and (k.customer_id = t.id
                            or (public.zella_digits(t.phone) is not null and k.phone_digits = public.zella_digits(t.phone))
                            or (t.email is not null and k.email_lower = lower(t.email)))
                       and (k.status = 'opted_out' or (k.recorded_at <= clock_timestamp() and not coalesce(k.recorded_at > public.zella_merge_marker_time(k.business_id, k.evidence), false)))
                     order by k.recorded_at desc, (k.status = 'opted_out') desc limit 1), false)
       -- both details the person typed, as every caller of zella_form_detail_blocked passes them: the phone may match the
       -- customer it was merged into while the email matches another who said don't call (CodeAnt P1 on #726). It reads
       -- the typed phone's service call consent itself (the one purpose-scoped check, ARC-7): a marketing call consent
       -- row alone doesn't block the service callback. The do-not flags are global by design (NN-8, fail safe), and
       -- zella_record_consent sets do_not_call for any call opt-out, marketing too, so a customer with that flag is not
       -- called (zella_can_contact above; CodeAnt P2 on #726)
       or public.zella_form_detail_blocked(new.business_id, 'call', 'transactional', public.zella_digits(v_hold ->> 'phone'),
                                           lower(nullif(btrim(coalesce(v_hold ->> 'email', '')), ''))) then
      v_cb_why := 'do_not_contact';
    elsif v_final = 'kept_separate'
       or (select count(*) from public.business_members m where m.business_id = new.business_id and m.status = 'active') <> 1
       or not exists (select 1 from public.business_members m where m.business_id = new.business_id and m.status = 'active' and m.role = 'owner') then
      v_cb_why := 'staff_follow_up';
    else
      begin
        v_cb := public.zella_create_callback(new.business_id, v_hold ->> 'phone', v_hold ->> 'reason', v_hold ->> 'priority', v_hold ->> 'summary',
                                             null, t.id, null, null, 'system', v_hold ->> 'automation');
        -- the callback it returned must be this customer's: zella_create_callback keeps one live callback per number and
        -- reason, so on a shared number it can return someone else's, or an unlinked one, updated. That one is never
        -- taken over (CodeAnt P2 on #726): raising here undoes this block's changes, so it stays exactly as it was, and
        -- staff call instead. With #725 applied the key includes the customer, so this only guards
        if not exists (select 1 from public.callbacks c where c.id = v_cb and c.business_id = new.business_id and c.customer_id = t.id) then
          raise exception 'CALLBACK_NOT_THIS_CUSTOMER';
        end if;
      exception
        -- a rule said no (zella_create_callback's own refusals; the code is kept, OBS-1): one about not contacting this
        -- person is final (NN-8: no task, as above); any other leaves the call to staff, below
        when check_violation or raise_exception then
          v_cb := null;
          if sqlerrm in ('DO_NOT_CONTACT', 'DO_NOT_CALL', 'OPTED_OUT', 'CONTACT_BLOCKED') then
            v_cb_why := 'do_not_contact';
          elsif sqlstate = '23514' or sqlerrm in ('NO_CONTACT', 'BUSINESS_NOT_FOUND', 'CALLBACK_NOT_THIS_CUSTOMER') then
            v_cb_why := 'refused:' || sqlstate;
          else
            v_cb_why := 'error:' || sqlstate;
          end if;
        -- anything else is a fault, not a rule: the staff's decision stands (the review stays resolved), no callback;
        -- staff are asked to call and the platform is alerted, below
        when others then
          v_cb := null;
          v_cb_why := 'error:' || sqlstate;
      end;
    end if;
    -- no automatic callback but nothing forbids the call (several members, kept separate, a refusal that isn't about
    -- contacting this person, or an error): staff call. One task and one notification in the owner's words (D-244,
    -- D-248, AUT-4). The lead's form is named by an explicit match on its source (NN-11): only zella_capture_web_lead
    -- ('website', 'website_chat') and zella_meta_capture_lead ('facebook', 'instagram') make these leads (run.sh checks
    -- it); any other source is never named wrongly: no task, the skip audited, the platform alerted to add the source
    if v_cb_why = 'staff_follow_up' or v_cb_why like 'refused:%' or v_cb_why like 'error:%' then
      v_form := case when l.source in ('website', 'website_chat') then 'website form'
                     when l.source in ('facebook', 'instagram') then 'Facebook or Instagram lead form' end;
      if v_form is null then
        perform public.zella_platform_alert('form_lead_source_unknown', 'Unrecognized lead form source',
          'A confirmed lead came from a form source we don''t have wording for, so no callback task was created. Please add this source.', 'warning',
          new.business_id, 'form_lead_source_unknown:' || new.id::text,
          jsonb_build_object('review', new.id, 'source', left(l.source, 40), 'callback', v_cb_why));
        v_cb_why := 'unknown_source';
      else
        -- the words are the owner's (D-248, Version A, and its Meta wording), exactly
        perform public.zella_create_task(new.business_id, t.id, 'follow_up',
          'Return call requested: ' || coalesce(nullif(btrim(concat_ws(' ', t.first_name, t.last_name)), ''), 'a form lead'),
          'This customer asked to be called back through your ' || v_form || '. Please call them at your earliest convenience.'
            || case when v_final = 'kept_separate' then ' The phone number they provided is in the notes.' else '' end,
          case when v_hold ->> 'priority' = 'high' then 'high' else 'normal' end, now(), null, 'automation', t.id);
        perform public.zella_notify(new.business_id, 'form_lead_call', 'New callback request',
          'A customer has requested a call back.', 'info', 'customers', t.id);
        -- a fault making the callback: the platform is told, and its words are now true (staff were asked to call)
        if v_cb_why like 'error:%' then
          perform public.zella_platform_alert('form_lead_callback_failed', 'Callback could not be created',
            'An error prevented the callback for a confirmed lead. The business''s staff have been asked to call.', 'warning',
            new.business_id, 'form_lead_callback_failed:' || new.id::text, jsonb_build_object('review', new.id, 'code', substr(v_cb_why, 7)));
        end if;
      end if;
    end if;
    update public.customers set metadata = jsonb_set(metadata, '{form_lead,callback_done}',
             jsonb_build_object('review', new.id, 'callback', v_cb, 'skipped', v_cb_why, 'at', now()))
     where id = l.id;
  end if;
  -- who confirmed it, which review and decision, what was recorded or skipped; never the typed phone or email (DB-13)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (new.business_id, v_by, 'consent.form_confirmed', 'customer', t.id,
          jsonb_build_object('review', new.id, 'decision', v_final, 'lead', l.id, 'recorded', v_done, 'skipped', v_skipped,
                             'callback', v_cb, 'callback_skipped', v_cb_why));
  return null;
end $f$;
revoke all on function public.zella_form_consent_confirm_trg() from public, anon, authenticated, service_role;
drop trigger if exists zella_form_consent_confirm on public.duplicate_reviews;
create trigger zella_form_consent_confirm after update of status on public.duplicate_reviews
  for each row execute function public.zella_form_consent_confirm_trg();

-- 2. exact text edits of the two capture functions, originals archived first; grants and owners are kept
do $$
declare r record; d text; v_new text; e record; n integer;
begin
  for r in select * from zella_form_lead_versions loop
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
    values ('zella_form_lead_match', r.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute v_new;
  end loop;
end $$;
commit;
