-- Undoes sql/zella_business_ai_model.sql exactly: zella_assistant_config comes back from zella_function_archive, then
-- the three functions and the empty business_ai_models table go. Refuses while any business has its own model
-- (ROLLBACK_HAS_CHOICES: an owner sets each back to the platform default first, so no owner's choice is lost
-- silently, DB-4), and refuses if zella_assistant_config changed after that file (ROLLBACK_DRIFT). Safe to run twice.
begin;
set local client_min_messages = warning;
-- read committed only: at repeatable read the count below could use a snapshot taken before the lock waits, miss a save
-- that commits meanwhile and drop it with the table (CodeAnt on #834)
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare a record; v_n bigint; v_now text;
begin
  if to_regclass('public.business_ai_models') is not null then
    -- locked before counting and held to commit, so no save can land between the check and the drop (bounded by
    -- lock_timeout: a save in flight makes this wait, then count it)
    execute 'lock table public.business_ai_models in access exclusive mode';
    execute 'select count(*) from public.business_ai_models' into v_n;
    if v_n > 0 then
      raise exception 'ROLLBACK_HAS_CHOICES: % business(es) have their own AI model; set each back to the platform default first', v_n;
    end if;
  end if;
  if to_regclass('public.zella_function_archive') is not null then
    for a in select * from public.zella_function_archive where migration = 'zella_business_ai_model' loop
      -- the archived text is exactly what was archived, or it is never executed (CodeAnt 4921390861)
      if md5(a.definition) is distinct from a.definition_md5 then
        raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived % was changed; nothing was undone', a.signature;
      end if;
      -- a function dropped since (v_now null) is drift too: never recreated below
      v_now := case when to_regprocedure(a.signature) is not null then md5(pg_get_functiondef(to_regprocedure(a.signature))) end;
      if v_now is null or v_now not in ('c7a61f718834af4aa822f26e294d1f14', '6d603e06934a166a52d2d3be94b254ea', a.definition_md5) then
        raise exception 'ROLLBACK_DRIFT: % changed after zella_business_ai_model; nothing was undone', a.signature;
      end if;
    end loop;
    for a in select * from public.zella_function_archive where migration = 'zella_business_ai_model' loop
      execute a.definition;
    end loop;
    delete from public.zella_function_archive where migration = 'zella_business_ai_model';
  end if;
end $$;
do $$ begin
  if position('zella_business_model_effective' in pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure)) > 0 then
    raise exception 'ROLLBACK_DRIFT: zella_assistant_config still uses zella_business_model_effective';
  end if;
end $$;
drop function if exists public.zella_business_model_save(uuid, text, text);
drop function if exists public.zella_business_model_get(uuid);
drop function if exists public.zella_business_model_effective(uuid);
drop table if exists public.business_ai_models;
commit;
