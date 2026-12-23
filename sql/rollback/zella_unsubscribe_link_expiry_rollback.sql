-- Exact rollback of sql/zella_unsubscribe_link_expiry.sql: the table, the four functions and the daily jobs go back as they were.
-- Refuses, changing nothing: UNSUBSCRIBE_LINKS_EXIST while any link exists (only its hash is kept, so the link a customer was sent
-- would stop working; NN-8, DB-4); ROLLBACK_DRIFT when a function or the table is neither that file's version nor the earlier one;
-- ROLLBACK_ARCHIVE when an archived original is missing or altered. With links out there, fix forward instead.
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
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
declare e record; a record; v_live text; v_cols text; v_i integer;
begin
  v_cols := (select string_agg(attname, ',' order by attname::text collate "C") from pg_attribute where attrelid = 'public.email_unsubscribe_tokens'::regclass and attnum > 0 and not attisdropped);
  if v_cols = 'business_id,created_at,customer_id,expires_at,id,token_hash' then
    lock table public.email_unsubscribe_tokens in access exclusive mode;
    if exists (select 1 from public.email_unsubscribe_tokens) then
      raise exception 'UNSUBSCRIBE_LINKS_EXIST: links were sent and only their hashes are kept; going back would break them';
    end if;
    alter table public.email_unsubscribe_tokens drop constraint email_unsubscribe_tokens_pkey, drop constraint email_unsubscribe_tokens_token_hash_key,
      drop constraint email_unsubscribe_tokens_token_hash_check;
    drop index public.email_unsubscribe_tokens_newest_idx, public.email_unsubscribe_tokens_expires_idx;
    alter table public.email_unsubscribe_tokens drop column id, drop column token_hash, drop column expires_at,
      add column token text not null default encode(extensions.gen_random_bytes(16), 'hex');
    alter table public.email_unsubscribe_tokens add constraint email_unsubscribe_tokens_pkey primary key (token),
      add constraint email_unsubscribe_tokens_business_id_customer_id_key unique (business_id, customer_id);
    comment on table public.email_unsubscribe_tokens is null;
  elsif v_cols <> 'business_id,created_at,customer_id,token' then
    raise exception 'ROLLBACK_DRIFT: email_unsubscribe_tokens has other columns (%)', v_cols;
  end if;
  for e in select * from (values
      ('public.zella_unsubscribe_token(uuid,uuid)', array['bddcbf249e937756814918eb5219f2aa'], array['9ca875b7afe58a0b2c032cbb00c467f9']),
      ('public.zella_unsubscribe_lookup(text)', array['24d10fcf5dbfad0ee6f87c22acdfef05'], array['d51da470933778b4b744004bb53c8fb8']),
      ('public.zella_unsubscribe_email(text)', array['90e424307e1e33acfe9b83c478531325', '5a0f48f280928d329ca5434419f06c5d', '09857a69481d9a23da4d95555bca5267'], array['fc56c7431499f06c255444e9b9c834dc', 'a34561fe27391a7c17912d983c89a077', 'a62253c065fa1cf7910cb2c27bcb799d']),
      ('public.zella_prepare_email(uuid,uuid,text,jsonb,text)', array['4e9eeb46d66f80238c3f1c20481fc066'], array['ee7b403c036b0788a171973cfd7705ad'])) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    continue when v_live = any (e.base);   -- already the earlier one
    v_i := array_position(e.want, v_live);
    if v_i is null then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_unsubscribe_link_expiry' and signature = e.sig;
    if not found or a.definition_md5 <> e.base[v_i] or md5(a.definition) <> e.base[v_i] then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base[v_i] then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  for e in select * from (values ('public.zella_unsubscribe_person(uuid,uuid)', 'bbf7b61c01715ef6e6da44fdd5e61045'), ('public.zella_unsubscribe_link_sweep()', '4b770d34be2914349e0592d3f2f4f23c')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since', e.sig; end if;
  end loop;
  if to_regnamespace('cron') is not null then
    perform cron.unschedule(jobname) from cron.job where jobname = 'zella_unsubscribe_link_sweep';
  end if;
  delete from public.zella_function_archive where migration = 'zella_unsubscribe_link_expiry';
end $do$;
drop function if exists public.zella_unsubscribe_link_sweep();
drop function if exists public.zella_unsubscribe_person(uuid, uuid);
commit;
