-- DB-2/3/4/7: patch only the receiver installed by zella_rollback_security.
-- Match a bare mailbox or a single angle address with an optional display name (RFC 5322 subset).
-- Fail closed on unsupported syntax, such as lists, comments and quoted local parts.
-- Resend's webhook signature authenticates the notification, not the sender's mailbox.
-- Deploy before the updated n8n inbound workflow; check the live hash read only before applying.
-- Rollback: sql/rollback/zella_inbound_email_sender_rollback.sql.
begin;
do $patch$
declare
  v_fn constant text := 'public.zella_receive_inbound_email(text,jsonb)';
  v_def text := pg_get_functiondef(to_regprocedure(v_fn));
begin
  if md5(v_def) = 'bb684d9b0046b598dcb915b5db77e3ec' then return; end if;
  if md5(v_def) is distinct from '1f3faa7e6a9fe868b8fd87c4cf22c880' then
    raise exception 'VERSION_MISMATCH: % is not the expected receiver', v_fn;
  end if;
  v_def := replace(v_def, $old$  v_from := lower(substring(coalesce(m ->> 'from', '') from '([A-Za-z0-9._%+''-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})'));$old$, $new$  -- Accept only one complete mailbox; a display name is never part of the match.
  if jsonb_typeof(m -> 'from') is distinct from 'string' or char_length(m ->> 'from') > 300 then
    return jsonb_build_object('result', 'ignored');
  end if;
  declare
    v_sender text := m ->> 'from';
    v_atom constant text := $re$[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+$re$;
    v_label constant text := $re$[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$re$;
    v_mailbox constant text := '(' || v_atom || '(?:\.' || v_atom || ')*@' || v_label || '(?:\.' || v_label || ')+)';
    v_display constant text := $re$(?:[[:alnum:]!#$%&'*+/=?^_`{|}~.-]+|"(?:[^"\\[:cntrl:]]|\\[^[:cntrl:]])*")$re$;
  begin
    v_from := lower(coalesce(
      substring(v_sender from '\A[ \t]*' || v_mailbox || '[ \t]*\Z'),
      substring(v_sender from '\A[ \t]*(?:' || v_display || '(?:[ \t]+' || v_display || ')*[ \t]*)?<' || v_mailbox || '>[ \t]*\Z')
    ));
  end;
  if v_from is null then return jsonb_build_object('result', 'ignored'); end if;$new$);
  if md5(v_def) is distinct from 'bb684d9b0046b598dcb915b5db77e3ec' then
    raise exception 'VERSION_MISMATCH: % did not produce the expected receiver', v_fn;
  end if;
  execute v_def;
end $patch$;
commit;
