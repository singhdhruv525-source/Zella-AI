-- Zella Voice: undo sql/zella_self_signup.sql exactly (self sign-up part 1). Drops the zella_signup_ functions, the
-- trigger zella_signup_live_guard_trg, the table signup_applications, the column businesses.origin (with its check and
-- its column grant) and the settings self_signup_live and signup_calls_consent (and the switch's catalog row), all made
-- by that file (a first install refuses any of them already there). Refuses while the switch is on
-- (ROLLBACK_SWITCH_ON), while a request to turn it on waits (ROLLBACK_REQUEST_WAITING), while any application or any
-- self signed up business exists (ROLLBACK_IN_USE: nothing recorded is deleted, DB-4) and when a function isn't that
-- file's version (ROLLBACK_DRIFT); nothing changes then. Safe to run twice. Read committed only, under the
-- zella_schema_change lock and the switch's own lock. Verify: tests/self_signup/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_live_switch:self_signup_live:', 0));
do $$
declare f record; v_in_use boolean := false;
  owned constant jsonb := '{
    "public.zella_signup_norm_name(text)": "df9659912fd6de652651b6791a67da04",
    "public.zella_signup_norm_domain(text)": "aebebe53c9fed78d4a2cc22627c39d23",
    "public.zella_signup_norm_phone(text)": "6a2f6d852c04733c047405e848924fd0",
    "public.zella_signup_norm_address(text,text,text,text)": "206d27eaa1212221ea745a6b16518aac",
    "public.zella_signup_rank(text)": "b8a9b676927030c162fba29ca31da682",
    "public.zella_signup_open_states()": "fd515162289a5897f85adb0e14a5265c",
    "public.zella_signup_gate(text,integer)": "16891fbb5d9d5fd174196df31989fcac",
    "public.zella_signup_audit(public.signup_applications,text,jsonb)": "b88cca3cf52407a24a4cd988c8f4e366",
    "public.zella_signup_flag(uuid)": "4ffb65f7c6de3e5dc42d7c3c27cae596",
    "public.zella_signup_live_guard()": "e0146efc737b29e225f9abaa14b43cc7",
    "public.zella_signup_email_exists(text,text)": "736527f4b4c8d6b316584342d785da0a",
    "public.zella_signup_start()": "5158a111368bf8dffe3ba638b5c599d8",
    "public.zella_signup_consent(text,text,text,boolean)": "7a86794922875e7e7a19d1962c47437d",
    "public.zella_signup_business_save(jsonb,uuid)": "48b4eb0ca0fd58cfdb9ea41382dd4b3d",
    "public.zella_signup_teach_save(text,jsonb,boolean)": "3bf3d8a3c05be21d440c00110078afa6",
    "public.zella_signup_voice_save(text,text[],text,text)": "c6f7c2d479fbe5ce720bf499179a7189",
    "public.zella_signup_plan_choose(text,text,text[])": "432a42c68ba0676d3e139c5fe61a63ac",
    "public.zella_signup_review_confirm(jsonb)": "5321891c395d0150f075b8ed20681b43",
    "public.zella_signup_status()": "316f2e3dce9483c177239bc5c5e8ef9a"
  }';
begin
  if to_regclass('public.signup_applications') is not null then
    for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
      if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
        raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_self_signup.sql installed', f.sig;
      end if;
    end loop;
    lock table public.signup_applications in access exclusive mode;
    if exists (select 1 from public.signup_applications) then
      raise exception 'ROLLBACK_IN_USE: sign-up applications exist; they are kept (DB-4)';
    end if;
  end if;
  if exists (select 1 from public.platform_settings where key = 'self_signup_live' and value = 'true'::jsonb) then
    raise exception 'ROLLBACK_SWITCH_ON: self_signup_live is on; an owner turns it off first';
  end if;
  if to_regclass('public.live_switch_requests') is not null and exists (select 1 from public.live_switch_requests
       where switch_key = 'self_signup_live' and status = 'requested' and expires_at > now()) then
    raise exception 'ROLLBACK_REQUEST_WAITING: a request to turn self_signup_live on is waiting; cancel it first';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'businesses' and column_name = 'origin') then
    execute 'select exists (select 1 from public.businesses where origin <> ''team'')' into v_in_use;   -- dynamic: the column may be gone on a second run
    if v_in_use then raise exception 'ROLLBACK_IN_USE: a self signed up business exists; it is kept (DB-4)'; end if;
  end if;
end $$;
drop trigger if exists zella_signup_live_guard_trg on public.businesses;
drop function if exists public.zella_signup_status();
drop function if exists public.zella_signup_review_confirm(jsonb);
drop function if exists public.zella_signup_plan_choose(text, text, text[]);
drop function if exists public.zella_signup_voice_save(text, text[], text, text);
drop function if exists public.zella_signup_teach_save(text, jsonb, boolean);
drop function if exists public.zella_signup_business_save(jsonb, uuid);
drop function if exists public.zella_signup_consent(text, text, text, boolean);
drop function if exists public.zella_signup_start();
drop function if exists public.zella_signup_email_exists(text, text);
drop function if exists public.zella_signup_live_guard();
drop function if exists public.zella_signup_flag(uuid);
do $$ begin
  if to_regclass('public.signup_applications') is not null then
    drop function if exists public.zella_signup_audit(public.signup_applications, text, jsonb);
    drop function if exists public.zella_signup_gate(text, integer);
  end if;
end $$;
drop function if exists public.zella_signup_open_states();
drop function if exists public.zella_signup_rank(text);
drop function if exists public.zella_signup_norm_address(text, text, text, text);
drop function if exists public.zella_signup_norm_phone(text);
drop function if exists public.zella_signup_norm_domain(text);
drop function if exists public.zella_signup_norm_name(text);
drop table if exists public.signup_applications;
do $$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'businesses' and column_name = 'origin') then
    revoke select (origin) on public.businesses from authenticated;
    alter table public.businesses drop constraint if exists businesses_origin_check;
    alter table public.businesses drop column origin;
  end if;
end $$;
delete from public.live_switch_catalog where key = 'self_signup_live';
delete from public.platform_settings where key in ('self_signup_live', 'signup_calls_consent');
commit;
