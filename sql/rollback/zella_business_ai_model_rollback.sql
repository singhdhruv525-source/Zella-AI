-- Undoes sql/zella_business_ai_model.sql exactly: zella_assistant_config comes back from zella_function_archive, then
-- the three functions and the empty business_ai_models table go. Refuses while any business has its own model
-- (ROLLBACK_HAS_CHOICES: an owner sets each back to the platform default first, so no owner's choice is lost
-- silently, DB-4), and refuses if zella_assistant_config changed after that file (ROLLBACK_DRIFT), if its archived text
-- changed (ROLLBACK_ARCHIVE_CHANGED), or if it isn't archived while anything of that file is left
-- (ROLLBACK_ARCHIVE_MISSING). Safe to run twice.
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
-- each function that file replaced (its fixed list, not only the rows the archive holds), before anything is
-- restored or dropped (CodeAnt 4921774385, 4922103340, 4922103760): the version before that file is already rolled
-- back; that file's version needs its archived original (ROLLBACK_ARCHIVE_MISSING); anything else, dropped included, is
-- a change made since and is never overwritten (ROLLBACK_DRIFT), archive or not
do $$
declare f record; v_live text; v_row boolean;
begin
  for f in select * from (values
      ('public.zella_assistant_config(uuid)', array['36ba71051bc6382c08e782d0a9754e20', '8855b416528f1a50618d982fb5ac77cf'], array['c7a61f718834af4aa822f26e294d1f14', '6d603e06934a166a52d2d3be94b254ea'])) v(sig, was, want) loop
    v_live := case when to_regprocedure(f.sig) is not null then md5(pg_get_functiondef(to_regprocedure(f.sig))) end;
    if v_live = any (f.was) then continue; end if;
    if v_live = any (f.want) then
      v_row := false;
      if to_regclass('public.zella_function_archive') is not null then
        v_row := exists (select 1 from public.zella_function_archive where migration = 'zella_business_ai_model' and signature = f.sig);
      end if;
      if not v_row then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was undone', f.sig; end if;
      continue;
    end if;
    raise exception 'ROLLBACK_DRIFT: % changed after zella_business_ai_model; nothing was undone', f.sig;
  end loop;
end $$;
do $$
declare a record; v_n bigint; v_now text; v_gone boolean;
begin
  -- the archived zella_assistant_config is gone while anything of this file is left: nothing to restore it from, so
  -- refuse whatever the config's text says (CodeAnt 4921747012). Nothing of it left (a run after a full rollback): fine.
  -- (two steps: one query naming a missing table fails before it runs, so the table is checked first)
  if to_regclass('public.zella_function_archive') is null then v_gone := true;
  else v_gone := not exists (select 1 from public.zella_function_archive
                              where migration = 'zella_business_ai_model' and signature = 'public.zella_assistant_config(uuid)'); end if;
  if v_gone and (to_regclass('public.business_ai_models') is not null
                 or to_regprocedure('public.zella_business_model_effective(uuid)') is not null
                 or to_regprocedure('public.zella_business_model_get(uuid)') is not null
                 or to_regprocedure('public.zella_business_model_save(uuid,text,text)') is not null) then
    raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived zella_assistant_config is missing; nothing was undone';
  end if;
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
