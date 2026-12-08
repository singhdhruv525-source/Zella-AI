-- Rollback of sql/zella_industry_launch_gate.sql: removes the gate trigger and zella_admin_business_pilot_set, puts
-- zella_create_business_draft back exactly as archived (production's version), and removes the columns this file
-- added, only while they hold nothing a person chose:
--   businesses.industry_pilot          removed only when this file added it (column comment) and no business is
--                                      marked as a pilot, kept otherwise (NOTICE);
--   industries.launch_state, regulated removed only when this file added them (column comment), and launch_state is
--                                      still not_launched everywhere and regulated is still exactly the BIZ-8 slugs;
--                                      kept otherwise, and always kept when claude/admin-industries-page's
--                                      zella_admin_industry_status_set exists (that file owns them then); regulated is
--                                      also kept while sql/zella_document_second_person.sql's zella_document_review_guard
--                                      exists (it reads the column; roll that file back first to remove it).
-- The industries this file launched (owner decision L7) go back to not_launched first, audited.
-- Refuses (ROLLBACK_DRIFT) if zella_create_business_draft is neither this file's version nor production's. Deletes no
-- customer data; audit rows stay. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_create_business_draft(jsonb)": ["83a944fdfe10d614387fafbaaaf395cb", "4b9c955a0ff429bd6eeb9faf11dfcd07"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then continue; end if;
    if md5(d) <> known -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % is not the version zella_industry_launch_gate.sql made', s; end if;
    select definition into d from public.zella_function_archive
     where migration = 'zella_industry_launch_gate' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_industry_launch_gate';
end $$;

-- owner decision L7: put back exactly the launches this file made (an industry still launched whose latest launch state
-- audit row is this file's), audited; a launch state a person changed since is left alone
do $$
declare r record;
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'launch_state') then return; end if;
  for r in execute $q$
    select i.id from public.industries i
     where i.launch_state = 'launched'
       and (select a.new_data ->> 'migration' from public.audit_logs a where a.action = 'industry.status_changed' and a.entity_id = i.id
             order by a.created_at desc, a.id desc limit 1) = 'zella_industry_launch_gate' for update$q$ loop
    execute 'update public.industries set launch_state = ''not_launched'' where id = $1' using r.id;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (null, null, 'industry.status_changed', 'industry', r.id, jsonb_build_object('launch_state', 'launched'),
            jsonb_build_object('launch_state', 'not_launched', 'reason', 'Rollback of the launch gate (owner decision L7 undone)',
                               'migration', 'zella_industry_launch_gate_rollback'));
  end loop;
end $$;

drop trigger if exists zella_business_industry_gate_trg on public.businesses;
drop function if exists public.zella_business_industry_gate();
drop function if exists public.zella_admin_business_pilot_set(uuid, boolean, text);

do $$
declare v_owned boolean := to_regprocedure('public.zella_admin_industry_status_set(uuid,text,boolean,text,boolean,text)') is null;
        v_used boolean;
  marked constant text := 'select col_description(''public.industries''::regclass, a.attnum) = ''zella_industry_launch_gate'' from pg_attribute a
                            where a.attrelid = ''public.industries''::regclass and a.attname = $1 and not a.attisdropped';
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'businesses' and column_name = 'industry_pilot') then
    execute 'select exists (select 1 from public.businesses where industry_pilot)' into v_used;
    if col_description('public.businesses'::regclass, (select a.attnum from pg_attribute a where a.attrelid = 'public.businesses'::regclass
                         and a.attname = 'industry_pilot' and not a.attisdropped)) is distinct from 'zella_industry_launch_gate' then
      null;   -- the column was there before this file: not this file's to remove
    elsif v_used then
      raise notice 'businesses.industry_pilot kept: businesses are marked as pilots';
    else
      alter table public.businesses drop column industry_pilot;
    end if;
  end if;
  execute marked into v_used using 'launch_state';
  if v_owned and v_used then
    execute 'select exists (select 1 from public.industries where launch_state <> ''not_launched'')' into v_used;
    if not v_used then alter table public.industries drop column launch_state; end if;   -- its check constraint goes with it
  end if;
  execute marked into v_used using 'regulated';
  if v_owned and v_used and to_regprocedure('public.zella_document_review_guard()') is not null then
    raise notice 'industries.regulated kept: zella_document_review_guard reads it';
    v_used := false;
  end if;
  if v_owned and v_used then
    execute 'select exists (select 1 from public.industries where regulated <> (slug in (''healthcare'',''dental'',''legal'',''financial-services'',''insurance'',''childcare'')))' into v_used;
    if not v_used then alter table public.industries drop column regulated; end if;
  end if;
end $$;

commit;
