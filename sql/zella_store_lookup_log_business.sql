-- Zella Voice: a store lookup is logged only against the business's own store connection (tenant isolation audit F-20; TEN-3, TEN-13).
-- WHY: zella_store_lookup_log updated a store connection by its id alone, so a lookup logged for Business A could set Business B's
--   connection to "error". Its one caller, zella_store_lookup_finish, checks the business first; the server's key could skip it.
-- WHAT IT CHANGES: both versions of the function refuse another business's connection (INTEGRATION_BUSINESS_MISMATCH, nothing
--   written), and the server's key can no longer call them directly. zella_store_lookup_finish still does.
-- VERSION GUARD (DB-3): production's versions or this file's; originals in zella_function_archive. Read committed,
--   zella_schema_change lock, safe to run twice (DB-2).
-- TESTS: tests/tenant_isolation_fixes/run.sh, tests/tenant_isolation/run.sh (F-20). Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_store_lookup_log_business_rollback.sql (exact). DEPLOY: with the owner's approval (NN-4). Database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare e record; d text; v_live text; v_skip boolean := false;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for e in select * from (values
    (1, 'public.zella_store_lookup_log(uuid,text,uuid,text,boolean)', '3dbfd03739d75cf18a816eaf0e17efce', 'ae2f02a3bd853a58fb57eb7d757a6e66', true, true,
     $o$begin
  insert into public.ai_tool_calls$o$,
     $n$begin
  /* zella_store_lookup_log_business: the store connection must be this business's (TEN-3, TEN-5) */
  if p_integration_id is not null and not exists (select 1 from public.integrations g where g.id = p_integration_id and g.business_id = p_business_id) then
    raise exception 'INTEGRATION_BUSINESS_MISMATCH';
  end if;
  insert into public.ai_tool_calls$n$),
    (2, 'public.zella_store_lookup_log(uuid,text,uuid,text,boolean,text)', '6e2502a58d327746c659679cc93f1560', '87fb2655b84befa7fff3eb91d9a1a78b', true, true,
     $o$begin
  insert into public.ai_tool_calls$o$,
     $n$begin
  /* zella_store_lookup_log_business: the store connection must be this business's (TEN-3, TEN-5) */
  if p_integration_id is not null and not exists (select 1 from public.integrations g where g.id = p_integration_id and g.business_id = p_business_id) then
    raise exception 'INTEGRATION_BUSINESS_MISMATCH';
  end if;
  insert into public.ai_tool_calls$n$)) v(n, sig, base, want, first, last, o, w) order by n loop
    if e.first then
      if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
      d := pg_get_functiondef(e.sig::regprocedure);
      v_live := md5(d);
      v_skip := v_live = e.want;   -- already this file's
      if not v_skip then
        if v_live <> e.base then raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', e.sig, v_live; end if;
        insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_store_lookup_log_business', e.sig, d, v_live)
        on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
      end if;
    end if;
    continue when v_skip;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
    d := replace(d, e.o, e.w);
    if e.last then
      execute d;
      if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then raise exception 'PATCH_FAILED: %', e.sig; end if;
    end if;
  end loop;
end $do$;
revoke execute on function public.zella_store_lookup_log(uuid,text,uuid,text,boolean), public.zella_store_lookup_log(uuid,text,uuid,text,boolean,text) from public, anon, authenticated, service_role;
commit;
