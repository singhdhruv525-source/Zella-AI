-- Zella Voice: at most 2 call attempts per sequence, for every business (owner decision PL2, 5 Dec 2026, D-103;
-- COM-4: "at most 2 call attempts per sequence", the platform contact ceiling no plan or setting raises; DB-3, DB-8,
-- DB-13, AUT-4, ARC-7).
-- WHY: docs/admin/PLAN_LIMITS_AUDIT.md (PR #280) section 3.3 and section 4 row 2. A missed-call callback was tried 3
-- times by default (callbacks.max_attempts default 3, and zella_create_callback used 3 when the automation had no
-- setting), and a business could choose 3 tries for missed-call and new-lead callbacks (zella_clean_automation_config).
-- WHAT CHANGES:
--   zella_call_attempts_ceiling()      new, immutable: 2, the one place for this number (ARC-7). The wider contact
--                                      ceiling (unprompted messages a day, D-38) is not built here.
--   zella_clean_automation_config      max_attempts of missed_call_follow_up and new_lead_callback: 1, 2 or 3 accepted
--                                      as before, saved as at most the ceiling (an industry default or an older app
--                                      sending 3 saves 2; 4 is refused as before, BAD_FIELD). quote_follow_up sends
--                                      texts or emails, not calls, and keeps 1 to 3. Exact text replacement, md5 guarded
--                                      and archived in zella_function_archive.
--   callbacks.max_attempts             default 2 (was 3); trigger zella_callback_attempts_cap (before insert, or update
--                                      of max_attempts, status or preferred_at) keeps any write at the ceiling, whichever
--                                      function writes it (zella_create_callback included, in production's version or a later
--                                      one), and a closed callback opened again too; one that stays closed keeps its
--                                      history. An open callback whose attempts are used up (a contacted one staff
--                                      schedule again after its 2nd attempt) gets auto_call off: staff call it, the AI
--                                      never makes a third call (its claim doesn't read max_attempts); not while its final
--                                      attempt is in progress (zella_release_call gives it back). A new sequence
--                                      (owner decision D-192, 5 Dec 2026, "AI tries again"): a staff member who moves
--                                      a callback the AI was calling, whose attempts are used up, to a new time (the
--                                      trigger also fires on preferred_at) resets attempts to 0, auto_call on, while
--                                      the business's call automation is on; one audit row 'callback.new_sequence'
--                                      (DB-13). A reschedule by the AI or a worker (no signed-in member) never does.
--   automations                        trigger zella_automation_attempts_cap (before insert, or update of
--                                      trigger_config or trigger_type) keeps a call automation's max_attempts at the
--                                      ceiling, whoever writes it (a save checked by the old cleaner and written after
--                                      this file included).
-- DATA (owner decision PL2 "cap at 2 now, for every business"; DB-5, DB-13): two bounded changes, both backed up in
--   zella_call_attempts_cap_backup (row security on, no grants) so the rollback restores them exactly, and one audit
--   row per business for each apply that lowers something ('automation.call_attempts_capped', before and after counts;
--   a second run lowers nothing and writes none):
--   - call automations (missed_call_follow_up, new_lead_callback) saved with max_attempts above 2: set to 2, so every
--     screen shows what will happen (UX-1);
--   - callbacks still open (not completed, cancelled, contacted or needs_review) with max_attempts above 2: set to 2.
--   - open callbacks already at their limit (attempts >= max_attempts) with auto_call on, as one staff reopened before
--     this file leaves it: auto_call off, staff call (the claim doesn't read max_attempts; COM-4); one whose final
--     attempt is in progress keeps it. Kept as kind 'callback_ai_off' for the rollback.
--   An open callback that already had its 2 attempts and waits for a third (its claim doesn't read max_attempts) would
--     still get it, so the file refuses while one exists (WAITING_FOR_A_THIRD_TRY, nothing changes): staff close those
--     first (DEPLOY_ORDER step 2). A call already in progress ends as zella_record_callback_attempt decides (its
--     attempts reach max_attempts: needs_review).
--   - the industries' starting choices for those two automations (industry_configurations.automation_defaults, seeded
--     by sql/zella_industry_data.sql, and industry_automation_defaults) above 2: set to 2, kept in
--     zella_call_attempts_cap_industry_backup (platform configuration, no business; row security on, no grants), so
--     setup offers what the app offers (web/src/industryAutomations.js, CFG-05, BIZ-10).
--   Nothing else is rewritten; closed callbacks keep their history. Read only counts: docs/admin/DEPLOY_ORDER.md.
-- WHO CAN DO WHAT AFTER: owners and admins choose 1 or 2 tries; nobody gets a third in one sequence. A member who may
--   edit callbacks (owner, admin, manager, staff) who moves a used-up AI callback to a new time starts a new sequence.
-- VERSION GUARD (DB-3): zella_clean_automation_config must be production's version (md5 2891d840b4fb6e53359fe8f9156094c1)
--   or this file's (md5 in VERIFY); the new function and the two trigger functions must be absent or exactly this file's.
--   Otherwise VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2): a second run changes nothing.
-- VERIFY: select md5(pg_get_functiondef('public.zella_clean_automation_config(text,jsonb)'::regprocedure));
--   expected 2a33ae7080b0fef9244917116273e819; select column_default from information_schema.columns where table_name = 'callbacks'
--   and column_name = 'max_attempts'; expected 2.
-- TESTS: tests/call_attempts_cap/run.sh. ROLLBACK: sql/rollback/zella_call_attempts_cap_rollback.sql.
-- Deploy owner-provision-business and the web app (they offer 1 or 2 tries) before or with this file. Needs the
-- owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare d text; n text;
  sig constant text := 'public.zella_clean_automation_config(text,jsonb)';
  old_text constant text := $o$      when k = 'max_attempts' and p_type in ('missed_call_follow_up','new_lead_callback') then v_nums := array['1','2','3'];
$o$;
  new_text constant text := $n$      when k = 'max_attempts' and p_type in ('missed_call_follow_up','new_lead_callback') then
        -- zella_call_attempts_cap (COM-4, D-103): calls try at most the ceiling; 3 (an industry default or an older
        -- app) is saved as the ceiling, anything else outside 1 to 3 is refused as before
        if jsonb_typeof(v) <> 'number' or not ((v #>> '{}') = any (array['1','2','3'])) then raise exception 'BAD_FIELD:%', k; end if;
        v_out := v_out || jsonb_build_object(k, least((v #>> '{}')::int, public.zella_call_attempts_ceiling()));
        continue;
$n$;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.callbacks') is null or to_regclass('public.audit_logs') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_call_attempts_ceiling()'))) <> '069f28987fc1c55314e94fbe4bd11b17' then
    raise exception 'VERSION_MISMATCH: a different zella_call_attempts_ceiling already exists';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_callback_attempts_cap_trg()'))) <> 'ff6a819686d152ecf60fc3558d36837c' then
    raise exception 'VERSION_MISMATCH: a different zella_callback_attempts_cap_trg already exists';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_automation_attempts_cap_trg()'))) <> '6b25a2f97f545074b425312c29b84c72' then
    raise exception 'VERSION_MISMATCH: a different zella_automation_attempts_cap_trg already exists';
  end if;
  d := pg_get_functiondef(sig::regprocedure);
  if md5(d) <> '2a33ae7080b0fef9244917116273e819' then
    n := replace(d, old_text, new_text);
    if md5(d) <> '2891d840b4fb6e53359fe8f9156094c1' or md5(n) <> '2a33ae7080b0fef9244917116273e819' then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_call_attempts_cap', sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute n;   -- it calls zella_call_attempts_ceiling, created next in this transaction
  end if;
end $$;

-- an open callback that already had 2 attempts and waits for a third would still get it (its claim doesn't read
-- max_attempts), so the file refuses while one exists and changes nothing: staff close those first (CodeAnt, PR #286;
-- DEPLOY_ORDER step 2). The callbacks are locked against new writes until this file commits, so none appears after
-- the check.
lock table public.callbacks in share row exclusive mode;
do $$
declare n integer;
begin
  select count(*) into n from public.callbacks
   where max_attempts > 2 and attempts >= 2 and auto_call and status not in ('completed', 'cancelled', 'contacted', 'needs_review', 'in_progress');
  if n > 0 then
    raise exception 'WAITING_FOR_A_THIRD_TRY: % open callbacks already had 2 attempts and wait for a third; staff close them first (nothing changed)', n;
  end if;
end $$;

-- the ceiling, one place (ARC-7)
create or replace function public.zella_call_attempts_ceiling() returns integer
language sql immutable set search_path = public as $$ select 2 $$;
comment on function public.zella_call_attempts_ceiling() is
  'COM-4: the most call attempts in one sequence, for every business (owner decision PL2, 5 Dec 2026, D-103)';
revoke execute on function public.zella_call_attempts_ceiling() from public, anon;
grant execute on function public.zella_call_attempts_ceiling() to authenticated, service_role;

-- every callback write keeps at most the ceiling: a new callback, a change of max_attempts, and a closed callback that
-- is opened again (a contacted callback staff schedule again kept the 3 it was saved with; CodeAnt, PR #286). A
-- callback that stays closed keeps its history.
create or replace function public.zella_callback_attempts_cap_trg() returns trigger
language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' or new.max_attempts is distinct from old.max_attempts
     or new.status not in ('completed', 'cancelled', 'contacted', 'needs_review') then
    new.max_attempts := least(new.max_attempts, public.zella_call_attempts_ceiling());   -- COM-4, D-103
  end if;
  -- a new sequence (owner decision D-192, 5 Dec 2026, "AI tries again"; COM-4 counts attempts per sequence): a staff
  -- member who moves a callback whose AI attempts are used up to a new time starts a new sequence, attempts 0 and up to
  -- 2 more AI calls, recorded in the audit (DB-13). Members can't write callbacks themselves (select only), so a write
  -- under a signed-in member is one of the staff functions that already checked their role (zella_update_callback,
  -- zella_reschedule_callback); the AI and the workers write without one, and never reset the attempts. Only a callback
  -- the AI was calling, while the business's call automation is still on, as zella_create_callback decides.
  if tg_op = 'UPDATE' and auth.uid() is not null and new.preferred_at is distinct from old.preferred_at
     and old.status not in ('completed', 'cancelled', 'in_progress')
     and old.attempts >= least(old.max_attempts, public.zella_call_attempts_ceiling())
     and public.zella_can_edit(new.business_id)
     and new.reason not in ('needs_human', 'transfer_failed')
     and exists (select 1 from public.callback_attempts a where a.callback_id = new.id and a.initiated_by = 'system')
     and exists (select 1 from public.automations a where a.business_id = new.business_id and a.status = 'active'
                   and a.trigger_type = case when new.reason = 'new_lead' then 'new_lead_callback' else 'missed_call_follow_up' end
                   and coalesce(a.trigger_config ->> 'channel', 'call') = 'call') then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (new.business_id, auth.uid(), 'callback.new_sequence', 'callback', new.id,
            jsonb_build_object('attempts', old.attempts, 'max_attempts', old.max_attempts, 'status', old.status, 'auto_call', old.auto_call),
            jsonb_build_object('attempts', 0, 'auto_call', true, 'rule', 'COM-4', 'decision', 'D-192'));
    new.attempts := 0;
    new.auto_call := true;
  end if;
  -- any other open callback whose attempts are used up never gets another AI call: the claim doesn't read
  -- max_attempts, so one reopened without a new sequence is for staff to call (auto_call off; CodeAnt review, PR #286).
  -- Not while its final attempt is in progress: zella_record_callback_attempt ends it, and zella_release_call gives
  -- an attempt that was never made back to the AI (CodeAnt review, PR #286)
  if new.status not in ('completed', 'cancelled', 'contacted', 'needs_review', 'in_progress') and new.attempts >= new.max_attempts then
    new.auto_call := false;
  end if;
  return new;
end $$;
revoke execute on function public.zella_callback_attempts_cap_trg() from public, anon, authenticated;
drop trigger if exists zella_callback_attempts_cap on public.callbacks;
create trigger zella_callback_attempts_cap before insert or update of max_attempts, status, preferred_at on public.callbacks
  for each row execute function public.zella_callback_attempts_cap_trg();

-- every write of a call automation keeps at most the ceiling, whoever writes it: a save that checked its settings with
-- the cleaner before this file and writes after it is kept at the ceiling too (CodeAnt nitpick, PR #286; DB-8)
create or replace function public.zella_automation_attempts_cap_trg() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.trigger_type in ('missed_call_follow_up', 'new_lead_callback') and jsonb_typeof(new.trigger_config -> 'max_attempts') = 'number'
     and (new.trigger_config ->> 'max_attempts')::numeric > public.zella_call_attempts_ceiling() then
    new.trigger_config := jsonb_set(new.trigger_config, '{max_attempts}', to_jsonb(public.zella_call_attempts_ceiling()));   -- COM-4, D-103
  end if;
  return new;
end $$;
revoke execute on function public.zella_automation_attempts_cap_trg() from public, anon, authenticated;
drop trigger if exists zella_automation_attempts_cap on public.automations;
create trigger zella_automation_attempts_cap before insert or update of trigger_config, trigger_type on public.automations
  for each row execute function public.zella_automation_attempts_cap_trg();
alter table public.callbacks alter column max_attempts set default 2;

-- the saved values above the ceiling, kept for the rollback (exact restore, DB-4)
create table if not exists public.zella_call_attempts_cap_backup (
  kind text not null check (kind in ('automation', 'callback', 'callback_ai_off')),
  id uuid not null,
  business_id uuid not null,
  old_max_attempts integer,    -- automation and callback: the value lowered to 2
  old_auto_call boolean,       -- callback_ai_off: the auto_call turned off (true)
  primary key (kind, id),
  check ((kind in ('automation', 'callback') and old_max_attempts is not null) or (kind = 'callback_ai_off' and old_auto_call is not null))
);
alter table public.zella_call_attempts_cap_backup enable row level security;
revoke all on public.zella_call_attempts_cap_backup from public, anon, authenticated, service_role;

-- the industries' starting choices (platform configuration, BIZ-10), kept the same way
create table if not exists public.zella_call_attempts_cap_industry_backup (
  source text not null check (source in ('configuration', 'defaults')),
  industry_id uuid not null,
  trigger_type text not null check (trigger_type in ('missed_call_follow_up', 'new_lead_callback')),
  old_max_attempts integer not null,
  primary key (source, industry_id, trigger_type)
);
alter table public.zella_call_attempts_cap_industry_backup enable row level security;
revoke all on public.zella_call_attempts_cap_industry_backup from public, anon, authenticated, service_role;

do $$
declare r record; t text;
begin
  -- industries: industry_configurations.automation_defaults (what setup starts from) and industry_automation_defaults
  foreach t in array array['missed_call_follow_up', 'new_lead_callback'] loop
    insert into public.zella_call_attempts_cap_industry_backup (source, industry_id, trigger_type, old_max_attempts)
    select 'configuration', c.industry_id, t, (c.automation_defaults #>> array[t, 'settings', 'max_attempts'])::int
      from public.industry_configurations c
     where jsonb_typeof(c.automation_defaults #> array[t, 'settings', 'max_attempts']) = 'number'
       and (c.automation_defaults #>> array[t, 'settings', 'max_attempts'])::numeric > 2
    on conflict do nothing;
    update public.industry_configurations c set automation_defaults = jsonb_set(c.automation_defaults, array[t, 'settings', 'max_attempts'], '2'::jsonb), updated_at = now()
      from public.zella_call_attempts_cap_industry_backup k
     where k.source = 'configuration' and k.industry_id = c.industry_id and k.trigger_type = t
       and (c.automation_defaults #>> array[t, 'settings', 'max_attempts'])::numeric > 2;
  end loop;
  insert into public.zella_call_attempts_cap_industry_backup (source, industry_id, trigger_type, old_max_attempts)
  select 'defaults', d.industry_id, d.trigger_type, (d.config ->> 'max_attempts')::int from public.industry_automation_defaults d
   where d.trigger_type in ('missed_call_follow_up', 'new_lead_callback') and jsonb_typeof(d.config -> 'max_attempts') = 'number'
     and (d.config ->> 'max_attempts')::numeric > 2
  on conflict do nothing;
  update public.industry_automation_defaults d set config = jsonb_set(d.config, '{max_attempts}', '2'::jsonb)
    from public.zella_call_attempts_cap_industry_backup k
   where k.source = 'defaults' and k.industry_id = d.industry_id and k.trigger_type = d.trigger_type and (d.config ->> 'max_attempts')::numeric > 2;
end $$;

-- the rows this run backs up (and so lowers), for its audit rows below; dropped at commit
create temporary table zella_call_attempts_cap_run (kind text not null, business_id uuid not null) on commit drop;

do $$
declare r record;
begin
  -- automations
  with saved as (
    insert into public.zella_call_attempts_cap_backup (kind, id, business_id, old_max_attempts)
    select 'automation', a.id, a.business_id, (a.trigger_config ->> 'max_attempts')::int from public.automations a
     where a.trigger_type in ('missed_call_follow_up', 'new_lead_callback') and jsonb_typeof(a.trigger_config -> 'max_attempts') = 'number'
       and (a.trigger_config ->> 'max_attempts')::numeric > 2
    on conflict (kind, id) do nothing
    returning kind, business_id)
  insert into pg_temp.zella_call_attempts_cap_run select kind, business_id from saved;
  -- only a value still above 2: a second run never raises one a person lowered since (CodeAnt, PR #286)
  update public.automations a set trigger_config = jsonb_set(a.trigger_config, '{max_attempts}', '2'::jsonb), updated_at = now()
    from public.zella_call_attempts_cap_backup k
   where k.kind = 'automation' and k.id = a.id and jsonb_typeof(a.trigger_config -> 'max_attempts') = 'number'
     and (a.trigger_config ->> 'max_attempts')::numeric > 2;
  -- open callbacks
  with saved as (
    insert into public.zella_call_attempts_cap_backup (kind, id, business_id, old_max_attempts)
    select 'callback', c.id, c.business_id, c.max_attempts from public.callbacks c
     where c.max_attempts > 2 and c.status not in ('completed', 'cancelled', 'contacted', 'needs_review')
    on conflict (kind, id) do nothing
    returning kind, business_id)
  insert into pg_temp.zella_call_attempts_cap_run select kind, business_id from saved;
  update public.callbacks c set max_attempts = 2, updated_at = now()
    from public.zella_call_attempts_cap_backup k
   where k.kind = 'callback' and k.id = c.id and c.max_attempts > 2;
  -- open callbacks already at their limit with auto_call still on (one staff reopened before this file): the claim
  -- doesn't read max_attempts, so the AI is turned off and staff call it, never a third AI call (COM-4). One whose final
  -- attempt is in progress keeps it: zella_record_callback_attempt ends it (CodeAnt review, PR #286)
  with saved as (
    insert into public.zella_call_attempts_cap_backup (kind, id, business_id, old_auto_call)
    select 'callback_ai_off', c.id, c.business_id, true from public.callbacks c
     where c.auto_call and c.attempts >= c.max_attempts
       and c.status not in ('completed', 'cancelled', 'contacted', 'needs_review', 'in_progress')
    on conflict (kind, id) do nothing
    returning kind, business_id)
  insert into pg_temp.zella_call_attempts_cap_run select kind, business_id from saved;
  update public.callbacks c set auto_call = false, updated_at = now()
    from public.zella_call_attempts_cap_backup k
   where k.kind = 'callback_ai_off' and k.id = c.id and c.auto_call and c.attempts >= c.max_attempts
     and c.status not in ('completed', 'cancelled', 'contacted', 'needs_review', 'in_progress');
  -- one audit row per business for what this run lowered (DB-13): a second run lowers nothing and writes none; an
  -- apply after a rollback lowers the values again and records it again
  for r in select k.business_id, count(*) filter (where k.kind = 'automation') as autos, count(*) filter (where k.kind = 'callback') as cbs,
                  count(*) filter (where k.kind = 'callback_ai_off') as ai_off
             from pg_temp.zella_call_attempts_cap_run k
            group by k.business_id loop
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (r.business_id, null, 'automation.call_attempts_capped', 'business', r.business_id,
            jsonb_build_object('max_call_attempts_above', 2, 'automations', r.autos, 'open_callbacks', r.cbs, 'exhausted_callbacks_ai_off', r.ai_off),
            jsonb_build_object('max_call_attempts', 2, 'rule', 'COM-4', 'decision', 'D-103'));
  end loop;
end $$;
commit;
