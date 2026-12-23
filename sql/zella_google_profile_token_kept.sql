-- Zella Voice: when Google hands out a new refresh token for a business's Google profile sign-in, it replaces the one we keep, and
-- only a refusal of the one kept now asks the business to connect again (D-87, D-90; the rule of
-- sql/zella_oauth_token_rotation.sql for mail and calendars; AUT-10, SEC-14, NN-2, NN-11).
-- WHY: Google normally gives none on a refresh, but may. An unkept one would end the connection once the old one stops. And
--   zella_google_profile_refused knows the sign-in, not the token: one item of a run that still held the replaced token would
--   have a working connection marked "connect again", with a notice to the owner.
-- WHAT IT ADDS (two server only functions, no table; nothing existing changes):
--   1. zella_google_profile_token_rotated(business, sign-in, sent, new): under the connection's row lock, the kept token is
--      replaced only while the connection is connected, by that sign-in, and still holds the token that was sent. So two
--      items can't undo each other, and signing in again in between always wins. Answers saved, already_saved, superseded,
--      no_connection or bad_token. No token is ever in an answer, an error, an alert or an audit row.
--   2. zella_google_profile_token_refused(business, sign-in, sent): Google said that token no longer works (invalid_grant).
--      superseded, changing nothing, when another is kept by now; otherwise zella_google_profile_refused, as before.
-- If saving fails, the old token still works for now and the next run brings another new one; the workflow raises an alert.
-- VERSION GUARD (DB-3): both must be absent or this file's. Read committed, under the zella_schema_change lock. Safe to run twice.
-- TESTS: tests/google_profile_token/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_google_profile_token_kept_rollback.sql.
-- DEPLOY: with the owner's approval (NN-4), after sql/zella_google_profile_sign_in.sql, before the Review Replies workflow.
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
  if to_regclass('public.google_profile_connections') is null or to_regprocedure('public.zella_google_profile_refused(uuid,text,uuid)') is null
     or to_regclass('vault.decrypted_secrets') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_google_profile_sign_in.sql first';
  end if;
  for f in select * from (values ('public.zella_google_profile_token_rotated(uuid,uuid,text,text)', 'ed67e5eae34ccdd5c7557736fdc4e4b3'),
      ('public.zella_google_profile_token_refused(uuid,uuid,text)', 'a02c961db550c997dcfd1cdbca27bda5')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: a different % already exists', f.sig;
    end if;
  end loop;
end $$;

create or replace function public.zella_google_profile_token_rotated(p_business_id uuid, p_sign_in uuid, p_sent text, p_new text)
returns text language plpgsql security definer set search_path = '' as $function$
declare v_name text; v_secret uuid; v_kept text;
begin
  if p_sent is null or p_new is null or length(p_new) not between 10 and 10000 or p_new ~ '[[:cntrl:][:space:]]' then return 'bad_token'; end if;
  select c.vault_secret_name into v_name from public.google_profile_connections c
   where c.business_id = p_business_id and c.sign_in_id = p_sign_in and c.status = 'connected' for update;
  if v_name is null then return 'no_connection'; end if;
  select d.id, d.decrypted_secret into v_secret, v_kept from vault.decrypted_secrets d where d.name = v_name limit 1;
  if v_secret is null then return 'no_connection'; end if;
  if v_kept = p_new then return 'already_saved'; end if;
  if v_kept is distinct from p_sent then return 'superseded'; end if;
  perform vault.update_secret(v_secret, p_new);
  return 'saved';
end $function$;

create or replace function public.zella_google_profile_token_refused(p_business_id uuid, p_sign_in uuid, p_sent text)
returns text language plpgsql security definer set search_path = '' as $function$
declare c record; v_kept text;
begin
  if p_sign_in is null or p_sent is null then raise exception 'BAD_REQUEST'; end if;
  -- the connection first, the row a renewal, a new sign-in and a disconnect lock too
  select x.vault_secret_name, x.sign_in_id, x.status into c from public.google_profile_connections x where x.business_id = p_business_id for update;
  if c.status = 'connected' and c.sign_in_id = p_sign_in then
    select d.decrypted_secret into v_kept from vault.decrypted_secrets d where d.name = c.vault_secret_name limit 1;
    if v_kept is not null and v_kept <> p_sent then return 'superseded'; end if;   -- renewed meanwhile
  end if;
  return public.zella_google_profile_refused(p_business_id, 'invalid_grant', p_sign_in);
end $function$;
revoke all on function public.zella_google_profile_token_rotated(uuid, uuid, text, text) from public, anon, authenticated;
revoke all on function public.zella_google_profile_token_refused(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.zella_google_profile_token_rotated(uuid, uuid, text, text) to service_role;
grant execute on function public.zella_google_profile_token_refused(uuid, uuid, text) to service_role;
do $$
declare f record;
begin
  for f in select * from (values ('public.zella_google_profile_token_rotated(uuid,uuid,text,text)', 'ed67e5eae34ccdd5c7557736fdc4e4b3'),
      ('public.zella_google_profile_token_refused(uuid,uuid,text)', 'a02c961db550c997dcfd1cdbca27bda5')) v(sig, want) loop
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'PATCH_FAILED: % is not this file''s version (md5 %)', f.sig, md5(pg_get_functiondef(f.sig::regprocedure));
    end if;
  end loop;
end $$;
commit;
