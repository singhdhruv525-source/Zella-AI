-- Zella Voice: rollback of sql/zella_knowledge_cap.sql. Removes the trigger zella_knowledge_zcap_trg, the six functions
-- and businesses.knowledge_words_limit. Every knowledge item is kept, as it is. Refuses (CONTRACT_VALUES_EXIST) while a
-- Custom business has a contract value set: a rollback never deletes data (clear it first with
-- zella_admin_set_knowledge_words, which is audited). Refuses (VERSION_MISMATCH) when a function isn't the file's.
-- Read committed only, under the zella_schema_change lock; 3 second lock wait. Safe to run twice.
-- Verify: tests/knowledge_cap/run.sh.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare f record; v_set boolean := false;
begin
  for f in select * from (values
      ('public.zella_word_count(text)', '1d3bde8fafeee821dee2ec5ef618fc17'),
      ('public.zella_knowledge_words(uuid)', '5f4c1b4b3dacd4809f3c4ba1a5aa796e'),
      ('public.zella_knowledge_limit(uuid)', '4bb7f8a5c581ca69e0dd7f4f0737a81a'),
      ('public.zella_knowledge_usage(uuid)', 'a5bb2b6e7d985799891921f407bbc5fb'),
      ('public.zella_knowledge_cap()', 'ecfa9eea11b909364b5eb4d72d53ba2d'),
      ('public.zella_admin_set_knowledge_words(uuid,integer,text)', '1fad3259aca4367f1493d39910e294a0')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not sql/zella_knowledge_cap.sql''s version; nothing was rolled back', f.sig;
    end if;
  end loop;
  -- dynamic: after a first rollback the column is gone
  if exists (select 1 from pg_attribute where attrelid = 'public.businesses'::regclass and attname = 'knowledge_words_limit' and not attisdropped) then
    execute 'select exists (select 1 from public.businesses where knowledge_words_limit is not null)' into v_set;
  end if;
  if v_set then
    raise exception 'CONTRACT_VALUES_EXIST: a Custom business has a knowledge words contract value; clear it first. Nothing was rolled back';
  end if;
end $$;
drop trigger if exists zella_knowledge_zcap_trg on public.knowledge_items;
drop function if exists public.zella_knowledge_cap();
drop function if exists public.zella_admin_set_knowledge_words(uuid, integer, text);
drop function if exists public.zella_knowledge_usage(uuid);
drop function if exists public.zella_knowledge_limit(uuid);
drop function if exists public.zella_knowledge_words(uuid);
drop function if exists public.zella_word_count(text);
alter table public.businesses drop column if exists knowledge_words_limit;
commit;
