-- Zella Voice: every word Telnyx reserves for opting out also opts out here, and a text Telnyx blocks because the person
-- opted out is recorded as an opt out (audit finding T2, 22 Dec 2026; NN-8, COM-4).
-- WHY: three functions each had their own list of stop words and none had REVOKE, OPT OUT, OPTOUT or OPT-OUT. Someone who
--   texted one of those was blocked by Telnyx but stayed opted in here, was asked about as an unanswered text, and every
--   later text to them failed as a plain error that was tried again (Telnyx error 40300, "Blocked due to STOP message").
-- WHAT IT CHANGES (four functions, no table):
--   1. zella_sms_stop_keyword(text), the one list (production's, sql/zella_shared_number_stop.sql): adds REVOKE and OPTOUT.
--      It compares the letters only, as before, so OPT OUT, OPT-OUT and "Opt out." are OPTOUT, and STOP ALL is STOPALL.
--      Only a whole text that is one of the words counts, exactly as before: "cancel my appointment" and "end of the
--      week" are ordinary texts. CANCEL alone stays an opt out (Telnyx blocks on it whatever we do).
--   2. zella_handle_inbound_sms_keyword and 3. zella_check_response_times: ask that function instead of their own copy.
--   4. zella_update_outbound_sms(message, status, external id, error): also takes 'blocked' (the message is kept as
--      blocked, never as failed, so nothing tries it again) and records the person as opted out of that business's texts,
--      service and marketing, source 'system', unless they already are. START to the business opts them back in as today.
--   The words must equal web/supabase/functions/_shared/stopWords.ts, the list given to Telnyx (the tests compare them).
-- VERSION GUARD (DB-3): each function must be production's version or this file's, otherwise VERSION_MISMATCH and nothing
--   changes. Production's versions are kept in zella_function_archive. Read committed, under the zella_schema_change lock.
--   Safe to run twice (DB-2). Grants are unchanged (server only).
-- TESTS: tests/sms_stop_words/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_sms_stop_words_rollback.sql (exact; opt outs already recorded stay, NN-8).
-- DEPLOY: with the owner's approval (NN-4), before the three texting workflows that send 'blocked'.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare e record; d text; v_new text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.contact_consents') is null
     or to_regprocedure('public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)') is null
     or to_regprocedure('public.zella_digits(text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for e in select * from (values
    ('public.zella_sms_stop_keyword(text)', '0276cafa78919152e37bccd086becb50', 'f059fab185429dc542d3ac4df456113a',
     $o$'END', 'QUIT');$o$,
     $n$'END', 'QUIT', 'REVOKE', 'OPTOUT');$n$),
    ('public.zella_handle_inbound_sms_keyword(uuid,text,text)', '8edd6d1e4963e5c3e1bbb7474b543e00', '5cf991db95930c55abe90e5e864412a0',
     $o$  if k in ('STOP','STOPALL','UNSUBSCRIBE','CANCEL','END','QUIT') then$o$,
     $n$  if public.zella_sms_stop_keyword(p_body) is not null then   /* zella_sms_stop_words: the one list */$n$),
    ('public.zella_check_response_times()', '203013818b77ca5c03ba76b1677a410f', 'f8c168a107dfd50b1f49f6147404ad8f',
     $o$       and upper(regexp_replace(coalesce(m.message_body, ''), '[^A-Za-z]', '', 'g')) not in ('STOP','STOPALL','UNSUBSCRIBE','CANCEL','END','QUIT','START',$o$,
     $n$       and public.zella_sms_stop_keyword(m.message_body) is null   /* zella_sms_stop_words: the one list */
       and upper(regexp_replace(coalesce(m.message_body, ''), '[^A-Za-z]', '', 'g')) not in ('START',$n$),
    ('public.zella_update_outbound_sms(uuid,text,text,text)', '52e332108d42d3d9e56c893544c90278', '64f9c7230632fd1f46b9f5dab4e0eb2b',
     $o$  if p_status not in ('sent', 'failed') then raise exception 'INVALID_STATUS'; end if;$o$,
     $n$  if p_status not in ('sent', 'failed', 'blocked') then raise exception 'INVALID_STATUS'; end if;$n$),
    ('public.zella_update_outbound_sms(uuid,text,text,text)', null, '64f9c7230632fd1f46b9f5dab4e0eb2b',
     $o$  if not found then raise exception 'NOT_FOUND'; end if;
$o$,
     $n$  if not found then raise exception 'NOT_FOUND'; end if;
  /* zella_sms_stop_words: the carrier blocked it because this person opted out, so it is an opt out here too (NN-8) */
  if p_status = 'blocked' then
    perform public.zella_record_consent(m.business_id, 'sms', 'opted_out', 'system', null, m.to_number, null, u.purpose, null,
              jsonb_build_object('via', 'carrier_block', 'sms_message_id', m.id))
       from public.sms_messages m cross join (values ('marketing'), ('transactional')) u(purpose)
      where m.id = p_id and public.zella_digits(m.to_number) is not null
        and (select c.status from public.contact_consents c
              where c.business_id = m.business_id and c.channel = 'sms' and c.purpose = u.purpose
                and c.phone_digits = public.zella_digits(m.to_number) order by c.recorded_at desc limit 1) is distinct from 'opted_out';
  end if;
$n$)) v(sig, base, want, o, n) loop
    if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
    d := pg_get_functiondef(e.sig::regprocedure);
    if md5(d) = e.want then continue; end if;   -- already this file's
    if e.base is not null then
      if md5(d) <> e.base then raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', e.sig, md5(d); end if;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_sms_stop_words', e.sig, d, md5(d))
      on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
    end if;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
    v_new := replace(d, e.o, e.n);
    execute v_new;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> md5(v_new) then raise exception 'PATCH_FAILED: %', e.sig; end if;
  end loop;
  for e in select * from (values
    ('public.zella_sms_stop_keyword(text)', 'f059fab185429dc542d3ac4df456113a'), ('public.zella_handle_inbound_sms_keyword(uuid,text,text)', '5cf991db95930c55abe90e5e864412a0'),
    ('public.zella_check_response_times()', 'f8c168a107dfd50b1f49f6147404ad8f'), ('public.zella_update_outbound_sms(uuid,text,text,text)', '64f9c7230632fd1f46b9f5dab4e0eb2b')) v(sig, want) loop
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then
      raise exception 'PATCH_FAILED: % is not this file''s version (md5 %)', e.sig, md5(pg_get_functiondef(e.sig::regprocedure));
    end if;
  end loop;
end $$;
commit;
