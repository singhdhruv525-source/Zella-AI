-- Zella Voice: when a mail or calendar provider hands out a new refresh token, it replaces the one we keep, so a connection
-- doesn't stop when the old one ends (audit finding MS1, 22 Dec 2026; AUT-10, SEC-14, NN-2, NN-11).
-- WHY: Microsoft gives a new refresh token on every use and each lives 90 days from when it was issued
--   (learn.microsoft.com, "Refresh tokens in the Microsoft identity platform"). We kept the first one, so an Outlook mailbox
--   or calendar stopped about 90 days after it was connected. Google normally gives none on a refresh; if it does, it is kept.
-- WHAT IT ADDS (two server only functions, no table; nothing existing changes):
--   1. zella_oauth_token_rotated(kind, id, sent, new): kind mail (the queued email), calendar_queue (the sync item) or calendar
--      (the connection). Under the connection's row lock, the kept token is replaced only while it is still the one that was
--      sent, so two runs can't undo each other and a reconnect in between always wins. Answers saved, already_saved,
--      superseded, no_connection or bad_token. No token is ever in an answer, an error, an alert or an audit row.
--   2. zella_oauth_sign_in_refused(kind, id, sent): the provider said the sign in no longer works (invalid_grant) while a booking
--      was being copied. Only while the kept token is still the one that was sent: the calendar needs reconnecting, with one
--      alert and one notice to the owner (zella_calendar_mark_error). Reading busy times and sending mail already do this.
-- If saving fails, the old token still works (Microsoft doesn't revoke it) and the next run brings another new one; the
-- workflow raises an alert (oauth_token_not_saved).
-- VERSION GUARD (DB-3): both must be absent or this file's. Read committed, under the zella_schema_change lock. Safe to run twice.
-- TESTS: tests/oauth_token_rotation/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_oauth_token_rotation_rollback.sql.
-- DEPLOY: with the owner's approval (NN-4), before the Calendar Sync, Email Sender and Follow-up Emails workflows.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
begin
  if to_regclass('public.business_email_senders') is null or to_regclass('public.calendar_connections') is null or to_regclass('public.calendar_sync_queue') is null
     or to_regclass('vault.decrypted_secrets') is null or to_regprocedure('public.zella_calendar_mark_error(uuid,text,boolean)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values ('public.zella_oauth_token_rotated(text,uuid,text,text)', 'd57daf6b101823875d471da26a50ff57'),
      ('public.zella_oauth_sign_in_refused(text,uuid,text)', '168af5a1535e6518668c28b4a949b03f')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: a different % already exists', f.sig;
    end if;
  end loop;
end $$;

create or replace function public.zella_oauth_token_rotated(p_kind text, p_id uuid, p_sent text, p_new text)
returns text language plpgsql security definer set search_path = '' as $function$
declare v_name text; v_secret uuid; v_kept text;
begin
  if p_kind is null or p_kind not in ('mail', 'calendar_queue', 'calendar') then raise exception 'BAD_KIND'; end if;
  if p_sent is null or p_new is null or length(p_new) not between 10 and 10000 or p_new ~ '[[:cntrl:][:space:]]' then return 'bad_token'; end if;
  if p_kind = 'mail' then
    select s.mailbox_secret_name into v_name from public.business_email_senders s
     where s.business_id = (select e.business_id from public.email_messages e where e.id = p_id) and s.route = 'mailbox' for update;
  elsif p_kind = 'calendar_queue' then
    select c.vault_secret_name into v_name from public.calendar_connections c
     where c.business_id = (select q.business_id from public.calendar_sync_queue q where q.id = p_id) and c.status = 'active' for update;
  else
    select c.vault_secret_name into v_name from public.calendar_connections c where c.id = p_id and c.status = 'active' for update;
  end if;
  if v_name is null then return 'no_connection'; end if;
  select d.id, d.decrypted_secret into v_secret, v_kept from vault.decrypted_secrets d where d.name = v_name limit 1;
  if v_secret is null then return 'no_connection'; end if;
  if v_kept = p_new then return 'already_saved'; end if;
  if v_kept is distinct from p_sent then return 'superseded'; end if;
  perform vault.update_secret(v_secret, p_new);
  return 'saved';
end $function$;

create or replace function public.zella_oauth_sign_in_refused(p_kind text, p_id uuid, p_sent text)
returns text language plpgsql security definer set search_path = '' as $function$
declare c record; v_kept text;
begin
  if p_kind is distinct from 'calendar_queue' then raise exception 'BAD_KIND'; end if;
  select x.id, x.vault_secret_name, x.provider into c from public.calendar_connections x
   where x.business_id = (select q.business_id from public.calendar_sync_queue q where q.id = p_id) and x.status = 'active' for update;
  if c.id is null then return 'no_connection'; end if;
  select d.decrypted_secret into v_kept from vault.decrypted_secrets d where d.name = c.vault_secret_name limit 1;
  if v_kept is distinct from p_sent then return 'superseded'; end if;   -- connected again meanwhile
  perform public.zella_calendar_mark_error(c.id, case c.provider when 'outlook' then 'microsoft' else 'google' end || '_token_invalid_grant', true);
  return 'needs_reconnecting';
end $function$;
revoke all on function public.zella_oauth_token_rotated(text, uuid, text, text) from public, anon, authenticated;
revoke all on function public.zella_oauth_sign_in_refused(text, uuid, text) from public, anon, authenticated;
grant execute on function public.zella_oauth_token_rotated(text, uuid, text, text) to service_role;
grant execute on function public.zella_oauth_sign_in_refused(text, uuid, text) to service_role;
do $$
declare f record;
begin
  for f in select * from (values ('public.zella_oauth_token_rotated(text,uuid,text,text)', 'd57daf6b101823875d471da26a50ff57'),
      ('public.zella_oauth_sign_in_refused(text,uuid,text)', '168af5a1535e6518668c28b4a949b03f')) v(sig, want) loop
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'PATCH_FAILED: % is not this file''s version (md5 %)', f.sig, md5(pg_get_functiondef(f.sig::regprocedure));
    end if;
  end loop;
end $$;
commit;
