-- Rollback of sql/zella_messaging_profiles.sql: refuses while any business's profile is recorded (PROFILES_RECORDED:
-- a rollback never deletes data, DB-4; the profiles live at Telnyx and are removed there first, from the dashboard);
-- otherwise drops the five functions (each only while it is this file's version: ROLLBACK_DRIFT) and the empty table.
-- Read committed, under the zella_schema_change lock and the table's own lock (taken before the check). Safe to run twice.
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
declare f record;
begin
  if to_regclass('public.business_messaging_profiles') is not null then
    -- the table's lock first: a claim in flight finishes (and is seen below) or waits and then fails on the dropped table,
    -- so the handler never makes a Telnyx profile its finish can't record (CodeAnt on #823)
    lock table public.business_messaging_profiles in access exclusive mode;
    if exists (select 1 from public.business_messaging_profiles) then
      raise exception 'PROFILES_RECORDED: business messaging profiles are recorded; nothing was rolled back';
    end if;
  end if;
  for f in select * from (values
      ('public.zella_messaging_profile_claim(uuid,uuid)', 'a4c9f80babbb17902021e6523e9892cf'),
      ('public.zella_messaging_profile_finish(uuid,uuid,uuid,text,text,text)', 'fcdd6bbeeebbc5de13d2188357b681aa'),
      ('public.zella_messaging_profile_get(uuid,uuid)', '291e9acb652a96695b91e8a2378e3893'),
      ('public.zella_messaging_profile_numbers(uuid,uuid)', 'a8347618ec8becd013b2953d6cbc561d'),
      ('public.zella_messaging_profile_attached(uuid,uuid,text[])', '78fcc33e5937bf0aa19bd95ae40b41ba')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null then
      if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
        raise exception 'ROLLBACK_DRIFT: % changed since this file; nothing was rolled back', f.sig;
      end if;
    end if;
  end loop;
end $$;
drop function if exists public.zella_messaging_profile_claim(uuid, uuid);
drop function if exists public.zella_messaging_profile_finish(uuid, uuid, uuid, text, text, text);
drop function if exists public.zella_messaging_profile_get(uuid, uuid);
drop function if exists public.zella_messaging_profile_numbers(uuid, uuid);
drop function if exists public.zella_messaging_profile_attached(uuid, uuid, text[]);
drop table if exists public.business_messaging_profiles;
commit;
