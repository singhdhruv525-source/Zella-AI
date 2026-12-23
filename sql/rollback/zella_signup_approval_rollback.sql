-- Zella Voice: undo sql/zella_signup_approval.sql exactly: zella_signup_checklist_status(), zella_signup_gate(text,
-- integer) and zella_signup_checklist_gate(text) come back from zella_function_archive as they were, then this file's functions, its trigger on
-- billing_refunds and the signup_provision_jobs table go. Refuses, changing nothing:
--   ROLLBACK_DRIFT   one of this file's functions is not this file's version (someone changed it since)
--   ROLLBACK_IN_USE  self_signup_live is on, or a provisioning job exists, or an application waits for changes
--                    (a person decides what happens to them first)
--   ROLLBACK_ARCHIVE a replaced function's archived definition is missing
-- Decisions already made stay in signup_applications and the audit log; refunds and emails already queued stay (the
-- billing and email outboxes own them). Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/signup_approval/run.sh.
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
declare v_busy boolean;
begin
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false) then
    raise exception 'ROLLBACK_IN_USE: self_signup_live is on; switch it off first';
  end if;
  if to_regclass('public.signup_provision_jobs') is not null then
    execute 'select exists (select 1 from public.signup_provision_jobs)' into v_busy;
    if v_busy then raise exception 'ROLLBACK_IN_USE: a provisioning job exists; a person decides what happens to it first'; end if;
  end if;
  if to_regprocedure('public.zella_admin_signup_decide(uuid,text,text,jsonb,text)') is not null
     and exists (select 1 from public.signup_applications where status = 'changes_requested') then
    raise exception 'ROLLBACK_IN_USE: an application waits for changes asked here; a person decides what happens to it first';
  end if;
end $$;
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_reasons()": "3b50109c9f75ac974e2df8e6bfc7d1ff",
    "public.zella_signup_fresh_code()": "b904baf0bd9085d361291e0ed67e3e55",
    "public.zella_signup_mask_email(text)": "669d412a6304516a3fb750955f1e7e32",
    "public.zella_signup_html(text)": "afcdb7826c85e5e53c2537fe7487b3d4",
    "public.zella_signup_risk_words(jsonb)": "d042f1c0fff93b0d24fb2bd93498cbc1",
    "public.zella_signup_refund_state(uuid)": "2fa218769d1aae2da12016d6bfe33067",
    "public.zella_admin_signup_row(public.signup_applications)": "53161c6eb2b1b38d6f1a36ef7e2573f1",
    "public.zella_admin_signup_list(text,text,integer)": "00ab27694c21da0bb450cca0e07a1dc3",
    "public.zella_admin_signup_get(uuid)": "87e50d47bbfd5b028ce9e99a872c970d",
    "public.zella_admin_signup_decide(uuid,text,text,jsonb,text)": "893dd55539685aed1df4195811ebbcef",
    "public.zella_signup_refund_settled_trg()": "3b3bb571c66afcffd6389ab1e0c7b034",
    "public.zella_signup_checklist_status()": "539063eb78fdbeb76d20dfa0edc12f13",
    "public.zella_signup_gate(text,integer)": "6961ee2f725ea82c55b91b5e02946598",
    "public.zella_signup_checklist_gate(text)": "12ae65f90bfbdac4cc18e35f2e065ffd"
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    -- a replaced function already back at the archived version is fine (a second run)
    continue when to_regprocedure(f.key) is not null and f.key in ('public.zella_signup_checklist_status()', 'public.zella_signup_gate(text,integer)',
        'public.zella_signup_checklist_gate(text)')
      and md5(pg_get_functiondef(f.key::regprocedure)) in ('266e39bdea3fe54e5f9d3ba008fbdb1b', '2c8d42ada78cc2955a78d48db2d6c756', '76a3dec751fb1bf0bba5fc362f79922a');
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
end $$;
-- the replaced functions, as they were
do $$
declare a record; v_n int := 0;
begin
  if md5(pg_get_functiondef('public.zella_signup_checklist_status()'::regprocedure)) = '266e39bdea3fe54e5f9d3ba008fbdb1b'
     and md5(pg_get_functiondef('public.zella_signup_gate(text,integer)'::regprocedure)) = '2c8d42ada78cc2955a78d48db2d6c756'
     and md5(pg_get_functiondef('public.zella_signup_checklist_gate(text)'::regprocedure)) = '76a3dec751fb1bf0bba5fc362f79922a' then
    return;   -- already restored (a second run)
  end if;
  for a in select signature, definition, definition_md5 from public.zella_function_archive where migration = 'zella_signup_approval' loop
    execute a.definition;
    if md5(pg_get_functiondef(a.signature::regprocedure)) <> a.definition_md5 then
      raise exception 'ROLLBACK_ARCHIVE: % did not come back as archived', a.signature;
    end if;
    v_n := v_n + 1;
  end loop;
  if v_n <> 3 then raise exception 'ROLLBACK_ARCHIVE: % of 3 archived definitions found', v_n; end if;
end $$;
delete from public.zella_function_archive where migration = 'zella_signup_approval';
drop trigger if exists zella_signup_refund_settled on public.billing_refunds;
drop function if exists public.zella_signup_refund_settled_trg();
drop function if exists public.zella_admin_signup_decide(uuid,text,text,jsonb,text);
drop function if exists public.zella_admin_signup_get(uuid);
drop function if exists public.zella_admin_signup_list(text,text,integer);
drop function if exists public.zella_admin_signup_row(public.signup_applications);
drop function if exists public.zella_signup_refund_state(uuid);
drop function if exists public.zella_signup_risk_words(jsonb);
drop function if exists public.zella_signup_html(text);
drop function if exists public.zella_signup_mask_email(text);
drop function if exists public.zella_signup_fresh_code();
drop function if exists public.zella_signup_reasons();
drop table if exists public.signup_provision_jobs;
commit;
