-- Rollback of sql/zella_ai_model_gate.sql: removes the guard and the functions, so the model settings are saved as
-- before this file (platform_setting_save, once the edge function offers them again). ai_model_choices,
-- ai_model_eval_runs and ai_model_change_requests, with every row, are kept (a rollback never deletes data; they stay
-- server only, and applying the file again uses them). Refuses (ROLLBACK_DRIFT) while a change request is waiting or if
-- a function differs from that file's version. No setting's value changes. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- platform_settings carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare
  f record; v_busy boolean := false;
  mine constant jsonb := '{
    "public.zella_ai_model_keys()": "c1ec526de7721d5f89c86048742f1e8b",
    "public.zella_ai_model_guard()": "bc20c826c516d962bc6e6080b207024b",
    "public.zella_ai_model_choice_add(uuid,text,text,text)": "dbcb8f4231e766cc61336068a8565e76",
    "public.zella_ai_model_eval_record(text,text,boolean,integer,integer,text)": "d73b835c2040761348a41dba888b683c",
    "public.zella_ai_model_request(uuid,text,text,text)": "8f682fddee67c6da34162f84946ae4c9",
    "public.zella_ai_model_decide(uuid,uuid,boolean,text)": "a9e5296218c65e32741ea9c76684b4fb",
    "public.zella_ai_model_cancel(uuid,uuid)": "dcb9fd71e2cd6824574ed012f04085ba",
    "public.zella_ai_model_overview(uuid)": "f98fd30b664c327880e96277a88ebede"
  }';
begin
  if to_regclass('public.ai_model_change_requests') is not null then
    execute 'lock table public.ai_model_change_requests in share row exclusive mode';
    execute 'select exists (select 1 from public.ai_model_change_requests where status = ''requested'' and expires_at >= now())' into v_busy;
    if v_busy then raise exception 'ROLLBACK_DRIFT: an AI model change request is waiting; decide or cancel it first'; end if;
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_ai_model_gate.sql', f.sig;
    end if;
  end loop;
end $$;

drop trigger if exists zella_ai_model_guard on public.platform_settings;
drop function if exists public.zella_ai_model_overview(uuid);
drop function if exists public.zella_ai_model_cancel(uuid, uuid);
drop function if exists public.zella_ai_model_decide(uuid, uuid, boolean, text);
drop function if exists public.zella_ai_model_request(uuid, text, text, text);
drop function if exists public.zella_ai_model_eval_record(text, text, boolean, integer, integer, text);
drop function if exists public.zella_ai_model_choice_add(uuid, text, text, text);
drop function if exists public.zella_ai_model_guard();
drop function if exists public.zella_ai_model_keys();

commit;
