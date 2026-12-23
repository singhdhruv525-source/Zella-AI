-- Exact rollback of sql/zella_usage_as_charged.sql: the eight functions go back to the versions before it, from the archive, and
-- zella_call_minutes is dropped. The screens then show the other count again; no charge, record or setting changes. Refuses
-- (ROLLBACK_DRIFT, ROLLBACK_ARCHIVE) when something changed since. Read committed only, safe to run twice.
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
declare s text; d text; v_users text;
  known constant jsonb := '{
    "public.zella_usage_policy()": [
        "65ac9fd723c74129614dff8d6a9d5dfb",
        "ae4d7e936010391c4d7a494b5a1a3cfb"
    ],
    "public.zella_call_usage_totals(uuid,timestamp with time zone,timestamp with time zone)": [
        "39656e9fa783f87462a785eac268f0ec",
        "10cd8571b8bd695ecca340cc6e24830a"
    ],
    "public.zella_call_usage_records(uuid,timestamp with time zone,timestamp with time zone,integer,integer)": [
        "22039e6e2f803d73ca1c172e10d9a9a3",
        "3f1f4c518ee87420185f35af9b170d05"
    ],
    "public.zella_call_usage_summary(uuid,timestamp with time zone,timestamp with time zone)": [
        "43d91d29e3108ed7df48c37927ae9519",
        "36ca17c51bd08a0eb9f314bb967e1287"
    ],
    "public.zella_admin_call_usage(uuid,timestamp with time zone,timestamp with time zone,integer,integer)": [
        "fd0d8f36034c9dd2545087a85bfddb2c",
        "d68f0ef5daf17ff8aa392d5e492d26c5"
    ],
    "public.zella_usage_counts(uuid,timestamp with time zone,timestamp with time zone)": [
        "e686cfe0717090f2241755db6c194d99",
        "5b07bbd37dd0958d3be96fa625aeeaa5"
    ],
    "public.zella_call_allowance(uuid)": [
        "1ba3b3e9c193c28713f066166887d2e3",
        "cd641a68496d7799fd6a791dbab41221"
    ],
    "public.zella_platform_metrics(timestamp with time zone,timestamp with time zone)": [
        "715fb8e29bbb0a3b9b60cc32cada793d",
        "d63f5e6bdc3587122099a5592f66475d"
    ]
  }';   -- the version before, that file's
  made constant jsonb := '{
    "public.zella_call_minutes(uuid[])": "73289d8e2f7d24a7011518502fdb14c4"
  }';
begin
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> made ->> s then raise exception 'ROLLBACK_DRIFT: % changed since', s; end if;
    select string_agg(p.oid::regprocedure::text, ', ') into v_users from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.prosrc like '%' || substring(s from 'public\.(\w+)') || '%' and p.proname not in ('zella_call_minutes', 'zella_usage_policy', 'zella_call_usage_totals', 'zella_call_usage_records', 'zella_call_usage_summary', 'zella_admin_call_usage', 'zella_usage_counts', 'zella_call_allowance', 'zella_platform_metrics');
    if v_users is not null then raise exception 'ROLLBACK_DRIFT: % use(s) %; roll that back first', v_users, s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    d := case when to_regprocedure(s) is not null then md5(pg_get_functiondef(s::regprocedure)) end;
    if d is null or not (known -> s ? d) then raise exception 'ROLLBACK_DRIFT: % changed since', s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    continue when md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0;
    select definition into d from public.zella_function_archive where migration = 'zella_usage_as_charged' and signature = s;
    if d is null or md5(d) <> known -> s ->> 0 then raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', s; end if;
    execute d;
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: % did not come back as it was', s; end if;
  end loop;
  for s in select jsonb_object_keys(made) loop execute 'drop function if exists ' || s; end loop;
  delete from public.zella_function_archive where migration = 'zella_usage_as_charged';
end $$;
commit;
