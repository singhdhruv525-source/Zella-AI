-- Zella Voice: the unsubscribe link in an email works for one year from that email, and no link is readable in the database
-- (owner decision D-362, 23 Dec 2026; audit R6-1; NN-8, SEC-12, DB-3, ARC-7).
-- WHY: a customer had one link per business, kept as it is (32 characters, readable by whoever reads the table or a backup) and forever.
-- WHAT:
--   1. email_unsubscribe_tokens holds one row per LINK, several per customer: id, the link's sha256 (token_hash), created_at and
--      expires_at. The readable column is gone. The table's name, row security, tenant guard and foreign keys stay, so exports still
--      leave it out, a deleted business or customer still takes its links along, and erasing a customer keeps them (an opt-out is
--      always recorded, D-139); a row holds no personal detail.
--   2. zella_unsubscribe_token(business, customer) gives the newest link while it is under 30 days old, else a new one. The link is made
--      from the row's own id with the vault key of zella_contact_key (64 characters), so the same row always gives the same link and
--      nothing readable is kept. A link is accepted for a year and 38 days from the day it was made: the last email that carries
--      it goes out at most 30 days in, plus 7 days for a send that waited (and one for a leap day), so EVERY email's link works a full year. If the vault key
--      changes, links already sent keep working (they are looked up by hash) and the next email gets a new one.
--      With no key there is no link, and zella_prepare_email refuses the marketing email (marketing_email_not_ready): never one without.
--   3. zella_unsubscribe_lookup and zella_unsubscribe_email take 64 characters, and the old 32. A link past its time answers
--      {ok: false, reason: 'expired'}: nothing recorded, no business named. The opt-out always wins and the limits stay as they were;
--      the limits' own rows are keyed by the hash, never the link.
--   4. A link of a customer merged into another counts for the kept customer (zella_unsubscribe_person follows merged_into, in the same
--      business). sql/zella_merge_keeps_opt_out.sql does that in its own way too; both together are fine.
--   5. zella_unsubscribe_link_sweep (pg_cron, daily at 4:37) deletes a link 90 days after it stopped working. Until then its page can
--      still say why it doesn't work. Its own small job, as zella_quarantine_sweep: the shared daily list is being changed by a pending file.
-- OLD LINKS (production had none on 23 Dec 2026): each is hashed in place and works for a year from this change.
-- AN EMAIL TRIED AGAIN is the same email: sql/zella_email_same_key.sql keeps the first request, link included, so a new link
--   made meanwhile never changes it.
-- ORDER: after sql/zella_merge_keeps_opt_out.sql and sql/zella_consent_tie_opt_out.sql when they are to be applied: those two accept only
--   production's zella_unsubscribe_email, while this file accepts it before and after them.
-- VERSION GUARD (DB-3): each function replaced is a version named below, or this file's; the table is production's or this file's;
--   otherwise VERSION_MISMATCH and nothing changes. Originals in zella_function_archive. Read committed, zella_schema_change lock,
--   at most 3 seconds for the table's lock, safe to run twice (DB-2).
-- NEEDS: the vault key zella_contact_hash_key (sql/zella_contact_key.sql). It is read only inside the server and never returned.
-- TESTS: tests/unsubscribe_link_expiry/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_unsubscribe_link_expiry_rollback.sql: exact, and refuses (UNSUBSCRIBE_LINKS_EXIST) while any link exists,
--   because a hash can't be turned back into the link a customer was sent.
-- DEPLOY: with the owner's approval (NN-4), after the web app that opens 64 character links.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;

do $$
declare f record; v_cols text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.email_unsubscribe_tokens') is null
     or to_regprocedure('public.zella_contact_key(uuid,text)') is null or to_regprocedure('public.zella_rate_limit(text,integer,integer)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  v_cols := (select string_agg(attname, ',' order by attname::text collate "C") from pg_attribute where attrelid = 'public.email_unsubscribe_tokens'::regclass and attnum > 0 and not attisdropped);
  if v_cols not in ('business_id,created_at,customer_id,token', 'business_id,created_at,customer_id,expires_at,id,token_hash') then
    raise exception 'VERSION_MISMATCH: email_unsubscribe_tokens has other columns (%)', v_cols;
  end if;
  for f in select * from (values ('public.zella_unsubscribe_person(uuid,uuid)', 'bbf7b61c01715ef6e6da44fdd5e61045'), ('public.zella_unsubscribe_link_sweep()', '4b770d34be2914349e0592d3f2f4f23c')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: a different % already exists', f.sig;
    end if;
  end loop;
end $$;

-- the table: links by hash, several per customer
do $$ begin
  if exists (select 1 from pg_attribute where attrelid = 'public.email_unsubscribe_tokens'::regclass and attname = 'token' and not attisdropped) then
    lock table public.email_unsubscribe_tokens in access exclusive mode;
    alter table public.email_unsubscribe_tokens add column id uuid not null default gen_random_uuid(), add column token_hash text, add column expires_at timestamptz;
    update public.email_unsubscribe_tokens set token_hash = encode(sha256(convert_to(token, 'UTF8')), 'hex'), expires_at = now() + interval '1 year';
    alter table public.email_unsubscribe_tokens drop constraint email_unsubscribe_tokens_pkey, drop constraint email_unsubscribe_tokens_business_id_customer_id_key, drop column token;
    alter table public.email_unsubscribe_tokens alter column token_hash set not null, alter column expires_at set not null,
      add constraint email_unsubscribe_tokens_pkey primary key (id), add constraint email_unsubscribe_tokens_token_hash_key unique (token_hash),
      add constraint email_unsubscribe_tokens_token_hash_check check (token_hash ~ '^[0-9a-f]{64}$');
    create index email_unsubscribe_tokens_newest_idx on public.email_unsubscribe_tokens (business_id, customer_id, created_at desc);
    create index email_unsubscribe_tokens_expires_idx on public.email_unsubscribe_tokens (expires_at);
    -- the limits' rows used to be named after the link itself
    delete from public.rate_limits where key like 'unsub:%';
  end if;
end $$;
comment on table public.email_unsubscribe_tokens is 'Unsubscribe links in marketing emails, by hash only; each email''s link works a year (sql/zella_unsubscribe_link_expiry.sql, D-362): server only';

create or replace function public.zella_unsubscribe_person(p_business_id uuid, p_customer_id uuid) returns uuid
language plpgsql stable security definer set search_path = public as $function$
-- the customer a link counts for: the one it was sent to, or the one that record was merged into (same business, at most 20 steps)
declare v uuid := p_customer_id; n text;
begin
  for i in 1..20 loop
    select c.metadata ->> 'merged_into' into n from public.customers c where c.id = v and c.business_id = p_business_id;
    exit when n is null or n !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
      or not exists (select 1 from public.customers c where c.id = n::uuid and c.business_id = p_business_id);
    v := n::uuid;
  end loop;
  return v;
end $function$;

create or replace function public.zella_unsubscribe_link_sweep() returns integer
language plpgsql security definer set search_path = public as $function$
-- a link that stopped working is kept 90 days, so its page can say it is too old, then deleted. Opt-outs are never touched
declare n integer;
begin
  delete from public.email_unsubscribe_tokens where expires_at < now() - interval '90 days';
  get diagnostics n = row_count;
  return n;
end $function$;
revoke all on function public.zella_unsubscribe_person(uuid, uuid), public.zella_unsubscribe_link_sweep() from public, anon, authenticated, service_role;

do $do$
declare e record; d text; v_live text; v_new text;
begin
  for e in select * from (values
    ('public.zella_unsubscribe_token(uuid,uuid)', array['bddcbf249e937756814918eb5219f2aa'], array['9ca875b7afe58a0b2c032cbb00c467f9'], array[
$o$declare v text;
begin
  select token into v from public.email_unsubscribe_tokens where business_id = p_business_id and customer_id = p_customer_id;
  if v is null then
    insert into public.email_unsubscribe_tokens (business_id, customer_id) values (p_business_id, p_customer_id)
    on conflict (business_id, customer_id) do nothing;
    select token into v from public.email_unsubscribe_tokens where business_id = p_business_id and customer_id = p_customer_id;
  end if;
  return v;
end $o$,
$n$-- the link for an email sent now (zella_unsubscribe_link_expiry): the newest one under 30 days old, else a new one. Made from the row's
-- id with the vault key, never kept; null without the key
declare r public.email_unsubscribe_tokens; v text; v_id uuid := gen_random_uuid();
begin
  select * into r from public.email_unsubscribe_tokens
   where business_id = p_business_id and customer_id = p_customer_id and created_at > now() - interval '30 days'
   order by created_at desc, expires_at desc limit 1;
  if found then
    v := public.zella_contact_key(r.id, 'unsubscribe link');
    if encode(sha256(convert_to(v, 'UTF8')), 'hex') = r.token_hash then return v; end if;   -- else a link of the old form, or another key
  end if;
  v := public.zella_contact_key(v_id, 'unsubscribe link');
  if v is null then return null; end if;
  insert into public.email_unsubscribe_tokens (id, business_id, customer_id, token_hash, created_at, expires_at)
  values (v_id, p_business_id, p_customer_id, encode(sha256(convert_to(v, 'UTF8')), 'hex'), now(), now() + interval '1 year 38 days');
  return v;
end $n$]),
    ('public.zella_unsubscribe_lookup(text)', array['24d10fcf5dbfad0ee6f87c22acdfef05'], array['d51da470933778b4b744004bb53c8fb8'], array[
$o$declare v_name text;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{32}$' then return jsonb_build_object('ok', false); end if;$o$,
$n$declare v_name text; v_hash text; v_until timestamptz;
begin
  if p_token is null or p_token !~ '^([0-9a-f]{32}|[0-9a-f]{64})$' then return jsonb_build_object('ok', false); end if;
  v_hash := encode(sha256(convert_to(p_token, 'UTF8')), 'hex');$n$,
$o$  select b.name into v_name from public.email_unsubscribe_tokens t join public.businesses b on b.id = t.business_id where t.token = p_token;
  if not found then return jsonb_build_object('ok', false); end if;$o$,
$n$  select b.name, t.expires_at into v_name, v_until from public.email_unsubscribe_tokens t join public.businesses b on b.id = t.business_id where t.token_hash = v_hash;
  if not found then return jsonb_build_object('ok', false); end if;
  if v_until <= now() then return jsonb_build_object('ok', false, 'reason', 'expired'); end if;   -- D-362: too old, and nobody is named$n$,
$o$'unsub:view:' || p_token$o$, $n$'unsub:view:' || v_hash$n$]),
    ('public.zella_unsubscribe_email(text)', array['90e424307e1e33acfe9b83c478531325', '5a0f48f280928d329ca5434419f06c5d', '09857a69481d9a23da4d95555bca5267'],
      array['fc56c7431499f06c255444e9b9c834dc', 'a34561fe27391a7c17912d983c89a077', 'a62253c065fa1cf7910cb2c27bcb799d'], array[
$o$  if p_token is null or p_token !~ '^[0-9a-f]{32}$' then return jsonb_build_object('ok', false); end if;
  select * into t from public.email_unsubscribe_tokens where token = p_token;
  if not found then return jsonb_build_object('ok', false); end if;$o$,
$n$  if p_token is null or p_token !~ '^([0-9a-f]{32}|[0-9a-f]{64})$' then return jsonb_build_object('ok', false); end if;
  select * into t from public.email_unsubscribe_tokens where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  if not found then return jsonb_build_object('ok', false); end if;
  if t.expires_at <= now() then return jsonb_build_object('ok', false, 'reason', 'expired'); end if;   -- D-362: too old: nothing is recorded, and it says so
  t.customer_id := public.zella_unsubscribe_person(t.business_id, t.customer_id);   -- a merged customer's link counts for the kept one$n$,
$o$'unsub:save:' || p_token$o$, $n$'unsub:save:' || t.token_hash$n$]),
    ('public.zella_prepare_email(uuid,uuid,text,jsonb,text)', array['4e9eeb46d66f80238c3f1c20481fc066'], array['ee7b403c036b0788a171973cfd7705ad'], array[
$o$    v_unsub := v_base || '/u/' || public.zella_unsubscribe_token(p_business_id, p_customer_id);
$o$,
$n$    v_unsub := v_base || '/u/' || public.zella_unsubscribe_token(p_business_id, p_customer_id);
    /* zella_unsubscribe_link_expiry: never a marketing email without its link */
    if v_unsub is null then return jsonb_build_object('allowed', false, 'reason', 'marketing_email_not_ready', 'live', v_live); end if;
$n$])) v(sig, base, want, edits) loop
    if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
    d := pg_get_functiondef(e.sig::regprocedure); v_live := md5(d);
    continue when v_live = any (e.want);   -- already this file's
    if v_live <> all (e.base) then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', e.sig, v_live; end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_unsubscribe_link_expiry', e.sig, d, v_live)
    on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
    v_new := d;
    for i in 1..cardinality(e.edits) by 2 loop
      if (length(v_new) - length(replace(v_new, e.edits[i], ''))) / length(e.edits[i]) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
      v_new := replace(v_new, e.edits[i], e.edits[i + 1]);
    end loop;
    execute v_new;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want[array_position(e.base, v_live)] then
      raise exception 'PATCH_FAILED: % is not this file''s version (md5 %)', e.sig, md5(pg_get_functiondef(e.sig::regprocedure));
    end if;
  end loop;
end $do$;

do $do$ begin
  if to_regnamespace('cron') is null then return; end if;
  if not exists (select 1 from cron.job where jobname = 'zella_unsubscribe_link_sweep') then
    perform cron.schedule('zella_unsubscribe_link_sweep', '37 4 * * *', 'select public.zella_unsubscribe_link_sweep()');
  end if;
end $do$;
commit;
