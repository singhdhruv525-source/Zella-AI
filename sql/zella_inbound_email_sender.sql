-- Zella Voice: inbound email is matched to a customer only by its real sender mailbox (CodeRabbit security fix, PR #209).
-- WHY (TEN-11, SEC-13, SEC-21): zella_receive_inbound_email took the first address-like text anywhere in From, so a
-- display name holding a customer's address ("ana@example.com" <someone@example.net>) put the email on that customer's
-- conversation, and an "unsubscribe" email opted them out and suppressed their email. Now From must be exactly one
-- mailbox: a bare address, or a display name followed by one address in angle brackets. Only that address counts. A
-- From it can't read exactly (a list, a missing bracket, text after the address, a line break) is ignored, as a From
-- with no address already was (result 'ignored', nothing saved).
-- WHAT CHANGES: one line of zella_receive_inbound_email (the From parse); nothing else in the function, no grants.
-- DEPENDS ON: production's receiver (sql/zella_rollback_security.sql, md5 1f3faa7e6a9fe868b8fd87c4cf22c880).
-- VERSION GUARD (DB-3): production's md5 1f3faa7e6a9fe868b8fd87c4cf22c880 becomes 6a50df0218c690b415494d843fbacdcc
-- (see VERIFY); anything else stops with VERSION_MISMATCH. The old definition is archived in zella_function_archive.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the schema change lock hashtextextended('zella_schema_change', 0).
-- WHO CAN DO WHAT AFTER: unchanged; service role only (the n8n inbound email worker through the signed wrapper).
-- VERIFY: select md5(pg_get_functiondef('public.zella_receive_inbound_email(text,jsonb)'::regprocedure));
-- TESTS: tests/inbound_email_sender/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_inbound_email_sender_rollback.sql (exact; changes no messages or consent records).
-- Rules: TEN-11, SEC-13, SEC-21, NN-8, DB-1 to DB-4, QA-3.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $patch$
declare
  sig constant text := 'public.zella_receive_inbound_email(text,jsonb)';
  prod_md5 constant text := '1f3faa7e6a9fe868b8fd87c4cf22c880';
  new_md5 constant text := '6a50df0218c690b415494d843fbacdcc';
  anchor constant text := $old$  v_from := lower(substring(coalesce(m ->> 'from', '') from '([A-Za-z0-9._%+''-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})'));$old$;
  -- One mailbox only (RFC 5322 subset). The display name is never read for the address: it is unquoted words (any
  -- letters, no specials) or quoted strings; the address is the dot-atom in the final angle brackets, or the whole value.
  parse constant text := $new$  -- From is exactly one mailbox; only its address counts, never text in the display name (PR #209, TEN-11)
  v_from := case when jsonb_typeof(m -> 'from') = 'string' and char_length(m ->> 'from') <= 300 then lower(coalesce(
    substring(m ->> 'from' from '\A[ \t]*([A-Za-z0-9!#$%&''*+/=?^_`{|}~-]+(?:\.[A-Za-z0-9!#$%&''*+/=?^_`{|}~-]+)*@[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+)[ \t]*\Z'),
    substring(m ->> 'from' from '\A[ \t]*(?:(?:[^][()<>:;@\\,"[:space:][:cntrl:]]+|"(?:[^"\\[:cntrl:]]|\\[^[:cntrl:]])*")[ \t]*)*<([A-Za-z0-9!#$%&''*+/=?^_`{|}~-]+(?:\.[A-Za-z0-9!#$%&''*+/=?^_`{|}~-]+)*@[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+)>[ \t]*\Z'))) end;$new$;
  cur_def text := pg_get_functiondef(to_regprocedure(sig));
  cur_md5 text := md5(cur_def);
  archived_md5 text;
  new_def text;
begin
  if to_regprocedure(sig) is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  select md5(definition) into archived_md5 from public.zella_function_archive
    where migration = 'zella_inbound_email_sender' and signature = sig;
  if archived_md5 = prod_md5 and cur_md5 = new_md5 then return; end if;   -- already applied
  if archived_md5 is not null then
    raise exception 'VERSION_MISMATCH: % was replaced after this file archived it (md5 %); ask the owner', sig, cur_md5;
  end if;
  if cur_md5 is distinct from prod_md5 then
    raise exception 'VERSION_MISMATCH: % is not the version this file was written for (md5 %)', sig, cur_md5;
  end if;
  new_def := replace(cur_def, anchor, parse);
  if md5(new_def) is distinct from new_md5 then
    raise exception 'VERSION_MISMATCH: % did not produce the expected version (md5 %)', sig, md5(new_def);
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_inbound_email_sender', sig, cur_def, cur_md5);
  execute new_def;
end $patch$;
commit;
