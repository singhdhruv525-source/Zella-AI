-- Rollback of sql/zella_location_numbers.sql: puts zella_location_go_live_steps back exactly as archived, drops the four
-- triggers, the seven functions, the choice_revision column on location_test_calls and location_number_choices.
-- Refuses, changing nothing: ROLLBACK_DRIFT (a function changed since, or the archive is missing); ROLLBACK_BLOCKED (a
-- location's number choice is recorded: customer data, DB-4). Number orders are never touched. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- business_phone_numbers carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';
do $$
declare f record; d text; a text; v boolean;
  owned constant jsonb := '{
    "public.zella_location_number_choose(uuid,text,text,text)": "2361c5c38cc5cc0687ad6950719e4180",
    "public.zella_location_add_with_number(uuid,text,text,jsonb,uuid,text,text,text)": "c97527c539acdce80ed0d005a0376325",
    "public.zella_location_number_order(uuid,text,text,uuid)": "3cb0211e8dd2c342fcb2171ff2c730d0",
    "public.zella_location_chosen_number_trg()": "19170e7159282f4e1560ba4f74f9adfb",
    "public.zella_location_forward_verified_trg()": "43d2f05feed7c47129b908b7e50454de",
    "public.zella_location_choice_revision_trg()": "a267bf265f9357537459d806875b72af",
    "public.zella_location_test_call_choice_trg()": "83c768cff8ef7d3f9d4454ea1d08512d",
    "public.zella_location_number_clash(uuid)": "52f0363abd0131f955fbf8f6afad15c3",
    "public.zella_location_closed_orders_trg()": "b9a754fabd86371faa606543500338a3"
  }';
begin
  if to_regclass('public.location_email_intents') is not null then raise exception 'ROLLBACK_ORDER: roll back sql/zella_location_emails.sql first'; end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_location_numbers.sql', f.sig;
    end if;
  end loop;
  if to_regclass('public.location_number_choices') is null then return; end if;
  -- held to commit: no choice is saved and no trigger fires between the check and the drops
  lock table public.business_phone_numbers, public.location_test_calls, public.location_number_choices in access exclusive mode;
  execute 'select exists (select 1 from public.location_number_choices)' into v;
  if v then raise exception 'ROLLBACK_BLOCKED: a location''s number choice is recorded'; end if;
  d := pg_get_functiondef('public.zella_location_go_live_steps(uuid)'::regprocedure);
  if md5(d) <> '80cc9f710b98270a968134ce5b12832e' then
    if md5(d) <> '7702c6c60b54c69645c7051cd2c548c6' then raise exception 'ROLLBACK_DRIFT: zella_location_go_live_steps is neither version'; end if;
    select definition into a from public.zella_function_archive where migration = 'zella_location_numbers' and signature = 'public.zella_location_go_live_steps(uuid)'
       and definition_md5 = '80cc9f710b98270a968134ce5b12832e';
    if a is null then raise exception 'ROLLBACK_DRIFT: the archived zella_location_go_live_steps is missing'; end if;
    execute a;
  end if;
  delete from public.zella_function_archive where migration = 'zella_location_numbers';
end $$;
drop trigger if exists zella_location_forward_verified on public.location_test_calls;
drop trigger if exists zella_location_test_call_choice on public.location_test_calls;
drop trigger if exists zella_location_choice_revision on public.location_number_choices;
drop function if exists public.zella_location_test_call_choice_trg();
drop function if exists public.zella_location_choice_revision_trg();
do $$ begin
  if to_regclass('public.location_test_calls') is not null then alter table public.location_test_calls drop column if exists choice_revision; end if;
end $$;
drop trigger if exists zella_location_chosen_number on public.business_phone_numbers;
drop function if exists public.zella_location_forward_verified_trg();
drop function if exists public.zella_location_chosen_number_trg();
drop function if exists public.zella_location_number_order(uuid, text, text, uuid);
drop function if exists public.zella_location_number_clash(uuid);
drop trigger if exists zella_location_closed_orders on public.locations;
drop function if exists public.zella_location_closed_orders_trg();
drop function if exists public.zella_location_add_with_number(uuid, text, text, jsonb, uuid, text, text, text);
drop function if exists public.zella_location_number_choose(uuid, text, text, text);
drop table if exists public.location_number_choices;
commit;
