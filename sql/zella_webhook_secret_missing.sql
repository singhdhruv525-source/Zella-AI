-- Zella Voice: a missing email webhook signing secret is refused and seen (audit R2, 22 Dec 2026; SEC-11, TEN-4).
-- Purpose:
--   1. zella_n8n_resend_auth, replaced: it refuses exactly what it refused before. When the address key is right but that
--      endpoint's signing secret is missing, it also raises ONE urgent platform alert (webhook_secret_missing) naming the
--      missing secret, never its value, so refused events are noticed while Resend still retries them. The key is checked
--      first, so an outsider can't raise it. The alert closes itself when a correctly signed event is accepted.
--      It becomes volatile: PostgREST runs a stable function read only, and an alert is a write.
--   2. zella_resend_signature_ok, replaced: with no secret it answers 'bad', never 'off'. Nothing has called it since
--      sql/zella_n8n_webhook_auth.sql; this stops a later caller from finding an open answer.
-- "Refuse always", not only while email_live is on: production already refuses without the secret, nothing depends on
-- 'off', and an unsigned event could mark a good address as bounced or invent an email from a customer.
-- Replaces (archived in zella_function_archive, restored by the rollback): both functions, by md5 below.
-- Version guard (DB-3): each is the version it was written against or this file's; otherwise VERSION_MISMATCH and nothing
-- changes. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Needs, applied first: sql/zella_n8n_webhook_auth.sql.
-- Verify: tests/webhook_secret_missing/run.sh and tests/n8n_webhook_auth/test.sql (isolated database only).
-- Rollback: sql/rollback/zella_webhook_secret_missing_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare f record;
  replaced constant jsonb := '{
    "public.zella_n8n_resend_auth(text,text,text,text,text,text)": ["ff71ffe29db786bf48bf03e6a7d98e4f", "d0af0363e60e7155c437ec9136d553bb"],
    "public.zella_resend_signature_ok(text,text,text,text)": ["d1016038216087d144d5bf22bbf6c429", "e62e277241fade38c77e7fede783704a"]
  }';
begin
  if to_regclass('public.zella_function_archive') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or to_regprocedure('public.zella_resolve_platform_alerts(text,uuid,text,text)') is null then
    raise exception 'VERSION_MISMATCH: zella_function_archive or the platform alert functions are missing';
  end if;
  for f in select key, value from jsonb_each(replaced) loop
    if to_regprocedure(f.key) is null or not (f.value ? md5(pg_get_functiondef(to_regprocedure(f.key)))) then
      raise exception 'VERSION_MISMATCH: % is not the version this file replaces (md5 %)', f.key,
        case when to_regprocedure(f.key) is not null then md5(pg_get_functiondef(to_regprocedure(f.key))) end;
    end if;
    if md5(pg_get_functiondef(f.key::regprocedure)) = f.value ->> 1 and not exists (select 1 from public.zella_function_archive z
         where z.migration = 'zella_webhook_secret_missing' and z.signature = f.key and z.definition_md5 = f.value ->> 0) then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing', f.key;
    end if;
  end loop;
end $$;

insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_webhook_secret_missing', v.sig, pg_get_functiondef(v.sig::regprocedure), v.old
  from (values ('public.zella_n8n_resend_auth(text,text,text,text,text,text)', 'ff71ffe29db786bf48bf03e6a7d98e4f'),
               ('public.zella_resend_signature_ok(text,text,text,text)', 'd1016038216087d144d5bf22bbf6c429')) v(sig, old)
 where md5(pg_get_functiondef(v.sig::regprocedure)) = v.old
   and not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_webhook_secret_missing' and z.signature = v.sig);

create or replace function public.zella_n8n_resend_auth(p_key text, p_endpoint text, p_id text, p_timestamp text, p_signature text, p_raw text)
returns text language plpgsql volatile security definer set search_path = public, extensions as $$
declare v_secret text; v_key bytea; v_expect text; v_part text; v_ts bigint; v_url_key text; v_name text;
begin
  if p_endpoint not in ('inbound', 'events') or p_endpoint is null then return 'bad'; end if;
  select decrypted_secret into v_url_key from vault.decrypted_secrets where name = 'zella_resend_webhook_key' limit 1;
  if nullif(v_url_key, '') is null or p_key is null or
     sha256(convert_to(p_key, 'utf8')) <> sha256(convert_to(v_url_key, 'utf8')) then return 'bad'; end if;
  v_name := case p_endpoint when 'inbound' then 'zella_resend_inbound_signing_secret' else 'zella_resend_signing_secret' end;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = v_name limit 1;
  if nullif(v_secret, '') is null then   -- refused, and one alert: only after the address key was right
    perform public.zella_platform_alert('webhook_secret_missing',
      case p_endpoint when 'inbound' then 'Emails from customers are being refused' else 'Email delivery updates are being refused' end,
      'Resend is sending events, but the signing secret ' || v_name || ' is not saved in Supabase Vault, so they are refused. Copy it from Resend (Webhooks, Signing secret) into Vault. Resend retries for about a day.',
      'urgent', null, v_name);
    return 'bad';
  end if;
  if coalesce(p_id, '') = '' or coalesce(p_timestamp, '') !~ '^[0-9]{9,12}$' or coalesce(p_signature, '') = '' or p_raw is null then return 'bad'; end if;
  v_ts := p_timestamp::bigint;
  if abs(extract(epoch from now())::bigint - v_ts) > 300 then return 'bad'; end if;
  begin
    v_key := decode(regexp_replace(v_secret, '^whsec_', ''), 'base64');
  exception when others then return 'bad'; end;
  v_expect := encode(hmac(convert_to(p_id || '.' || p_timestamp || '.' || p_raw, 'utf8'), v_key, 'sha256'), 'base64');
  -- the header holds one or more "v1,<signature>" entries separated by spaces
  foreach v_part in array regexp_split_to_array(trim(left(p_signature, 500)), '\s+') loop
    if split_part(v_part, ',', 1) = 'v1'
       and encode(sha256(convert_to(split_part(v_part, ',', 2), 'utf8')), 'hex') = encode(sha256(convert_to(v_expect, 'utf8')), 'hex') then
      perform public.zella_resolve_platform_alerts('webhook_secret_missing', null, v_name, 'A signed event was accepted');
      return 'ok';
    end if;
  end loop;
  return 'bad';
end $$;

create or replace function public.zella_resend_signature_ok(p_id text, p_timestamp text, p_signature text, p_raw text)
returns text language plpgsql stable security definer set search_path = public, extensions as $$
declare v_secret text; v_key bytea; v_expect text; v_part text; v_ts bigint;
begin
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'zella_resend_signing_secret' limit 1;
  if nullif(v_secret, '') is null then return 'bad'; end if;   -- never 'off': no secret means refused
  if coalesce(p_id, '') = '' or coalesce(p_timestamp, '') !~ '^[0-9]{9,12}$' or coalesce(p_signature, '') = '' or p_raw is null then return 'bad'; end if;
  v_ts := p_timestamp::bigint;
  if abs(extract(epoch from now())::bigint - v_ts) > 300 then return 'bad'; end if;
  begin
    v_key := decode(regexp_replace(v_secret, '^whsec_', ''), 'base64');
  exception when others then return 'bad'; end;
  v_expect := encode(hmac(convert_to(p_id || '.' || p_timestamp || '.' || p_raw, 'utf8'), v_key, 'sha256'), 'base64');
  -- the header holds one or more "v1,<signature>" entries separated by spaces
  foreach v_part in array regexp_split_to_array(trim(left(p_signature, 500)), '\s+') loop
    if split_part(v_part, ',', 1) = 'v1'
       and encode(sha256(convert_to(split_part(v_part, ',', 2), 'utf8')), 'hex') = encode(sha256(convert_to(v_expect, 'utf8')), 'hex') then
      return 'ok';
    end if;
  end loop;
  return 'bad';
end $$;

revoke all on function public.zella_n8n_resend_auth(text,text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.zella_n8n_resend_auth(text,text,text,text,text,text) to service_role;
revoke all on function public.zella_resend_signature_ok(text,text,text,text) from public, anon, authenticated;
grant execute on function public.zella_resend_signature_ok(text,text,text,text) to service_role;

commit;
