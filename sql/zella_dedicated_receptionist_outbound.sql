-- Zella Voice: a dedicated receptionist for every business, step 3 part 4: outgoing calls use the business's own saved
-- assistant and one of its own numbers (owner decision D-276, 9 Dec 2026; spec
-- docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md §5.3, §5.4; REQ-VOX-ISO-02, TEN-8, COM-11, Q5).
-- Needs sql/zella_dedicated_receptionist_calls.sql (zella_assistant_parts). Nothing here dials anything.
--   zella_call_config(business, preferred_number)   server only. While dedicated_receptionist_live is off, or for a
--       business outside the pilot, exactly today's zella_call_config() (the shared assistant and number, live only
--       with calls_live). Otherwise mode 'dedicated': the business's own Vapi assistant id and the saved prompt's
--       variables, only while its row is active, in sync and holds the current settings (else it is marked dirty to
--       catch up); the Vapi id of one of its own ACTIVE numbers: the number the original call came in on, else its
--       oldest; never a paused number, never another business's, never the shared assistant. live = calls_live and
--       both found. With calls_live on and the assistant not ready: hold 'assistant_not_ready' (or 'number_not_ready').
--   zella_claim_callback_calls (production's 6389cceb, replaced, archived) and zella_claim_followup_calls (production's
--       b5cfa7ee, two exact text changes, archived): each claimed item gets its own business's config. A held item is
--       never handed out: a callback is released (zella_release_call, the reason, 15 minutes, no attempt used); a
--       follow-up task is put back 15 minutes before it is claimed (no attempt used). The overdue-callback alerts
--       (sql/zella_callback_alerts.sql) bring in a person as today (Q5: hold it). With the switch off every claim is
--       exactly today's.
-- Read committed only, under the zella_schema_change lock; 3 second lock wait. Version guard: the new function absent or
-- exactly this file's; each claim production's version or this file's, otherwise VERSION_MISMATCH. Safe to run twice.
-- Needs the owner's approval before it is applied (NN-4). Verify: tests/dedicated_receptionist_outbound/run.sh.
-- Rollback: sql/rollback/zella_dedicated_receptionist_outbound_rollback.sql.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare f record; d text;
begin
  if to_regprocedure('public.zella_call_config(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_call_config(uuid,text)'))) <> '2806c6fde4873f16c2ce85f1042c22f8' then
    raise exception 'VERSION_MISMATCH: public.zella_call_config(uuid,text) already exists and is not this file''s version';
  end if;
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_assistant_parts(uuid)') is null
     or to_regprocedure('public.zella_assistant_mark_dirty(uuid,text)') is null or to_regprocedure('public.zella_call_config()') is null
     or to_regprocedure('public.zella_release_call(text,uuid,text,integer)') is null or to_regprocedure('public.zella_claim_callbacks(integer)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_dedicated_receptionist_calls.sql first (or the outbound call functions are missing)';
  end if;
  for f in select * from (values
      ('public.zella_claim_callback_calls(integer)', '6389cceb9df0407cb59462280ec42762', 'd419da9af81ef16164afbc430f625d48'),
      ('public.zella_claim_followup_calls(integer,text[])', 'b5cfa7ee6972b2509adf7ea56565327d', '9b8bb557461beb30ee463b50401ec3eb')) v(sig, base, mine) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.base then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_dedicated_receptionist_outbound', f.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> f.mine then
      raise exception 'VERSION_MISMATCH: % is neither production''s version (%) nor this file''s', f.sig, f.base;
    end if;
  end loop;
end $$;

CREATE OR REPLACE FUNCTION public.zella_call_config(p_business_id uuid, p_preferred_number text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_base jsonb := public.zella_call_config(); r public.business_assistants; pr jsonb; v_num text; v_ready boolean := false; v_calls boolean; v_hash text;
begin
  -- the switch off, or a business outside the pilot: today's answer exactly (§5.4: until the contract step)
  if p_business_id is null or not public.zella_dedicated_receptionist_live() or not public.zella_assistant_in_scope(p_business_id) then
    return v_base;
  end if;
  v_calls := coalesce(public.zella_setting('calls_live', 'false'::jsonb) = 'true'::jsonb, false);
  -- one of the business's own active numbers (COM-11): the one the original call came in on, else its oldest
  select n.vapi_phone_number_id into v_num from public.business_phone_numbers n
   where n.business_id = p_business_id and n.status = 'active' and nullif(trim(coalesce(n.vapi_phone_number_id, '')), '') is not null
   order by (n.e164 is not distinct from p_preferred_number) desc, n.created_at, n.id limit 1;
  -- its own saved assistant, only while it holds exactly the current settings
  select * into r from public.business_assistants a where a.business_id = p_business_id;
  if found and r.lifecycle = 'active' and r.vapi_assistant_id is not null then
    pr := public.zella_assistant_parts(p_business_id);
    v_hash := md5((pr -> 'stable')::text);
    v_ready := coalesce((pr ->> 'ready_to_send')::boolean, false) and r.sync = 'in_sync' and r.synced_hash = v_hash;
    if coalesce((pr ->> 'ready_to_send')::boolean, false) and r.synced_hash is distinct from v_hash then
      perform public.zella_assistant_mark_dirty(p_business_id, 'call');   -- catch up without waiting for the sweep
    end if;
  end if;
  return jsonb_strip_nulls(jsonb_build_object('mode', 'dedicated',
    'assistant_id', case when v_ready then r.vapi_assistant_id end,
    'phone_number_id', v_num,
    'variables', case when v_ready then pr -> 'variables' end,
    'hold', case when not v_calls then null when not v_ready then 'assistant_not_ready' when v_num is null then 'number_not_ready' end))
    || jsonb_build_object('live', v_calls and v_ready and v_num is not null);
end $function$;
revoke all on function public.zella_call_config(uuid, text) from public, anon, authenticated;
grant execute on function public.zella_call_config(uuid, text) to service_role;

do $$
declare d text; n text;
  sig constant text := 'public.zella_claim_callback_calls(integer)';
begin
  if md5(pg_get_functiondef(sig::regprocedure)) = '6389cceb9df0407cb59462280ec42762' then
    n := $f$CREATE OR REPLACE FUNCTION public.zella_claim_callback_calls(p_limit integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare x jsonb; v_cfg jsonb; v_res jsonb := '[]'::jsonb;
begin
  /* zella_dedicated_receptionist_outbound: each callback gets its own business's config (D-276 §5.4) */
  for x in select e from jsonb_array_elements(public.zella_claim_callbacks(p_limit)) e loop
    v_cfg := public.zella_call_config((x #>> '{business,id}')::uuid,
               (select c.to_number from public.callbacks cb join public.calls c on c.id = cb.call_id and c.business_id = cb.business_id
                 where cb.id = (x ->> 'callback_id')::uuid));
    if v_cfg ->> 'hold' is not null then
      -- held, never dialled: no attempt used, back in 15 minutes; the overdue-callback alerts bring in a person
      perform public.zella_release_call('callback', (x ->> 'callback_id')::uuid, v_cfg ->> 'hold', 15);
      continue;
    end if;
    v_res := v_res || jsonb_build_array(x || jsonb_build_object('source', 'callback', 'id', x ->> 'callback_id') || v_cfg);
  end loop;
  return v_res;
end $function$
$f$;
    execute n;
  end if;
  if md5(pg_get_functiondef(sig::regprocedure)) <> 'd419da9af81ef16164afbc430f625d48' then
    raise exception 'VERSION_MISMATCH: % is not this file''s version', sig;
  end if;
end $$;

-- zella_claim_followup_calls: two exact text changes on production's version
do $$
declare d text; n text;
  sig constant text := 'public.zella_claim_followup_calls(integer,text[])';
  old1 constant text := $o$  v_res jsonb := '[]'::jsonb; v_cfg jsonb := public.zella_call_config();$o$;
  new1 constant text := $n$  v_res jsonb := '[]'::jsonb; v_cfg jsonb;$n$;
  old2 constant text := $o$    select a.id, a.title, a.start_time into v_appt from public.appointments a where a.id = v_task.appointment_id;
    update public.followup_tasks set status = 'in_progress'$o$;
  new2 constant text := $n$    /* zella_dedicated_receptionist_outbound: the task's own business's config (D-276 §5.4); held while its assistant isn't ready */
    v_cfg := public.zella_call_config(v_task.business_id, (select c.to_number from public.calls c where c.id = v_task.call_id and c.business_id = v_task.business_id));
    if v_cfg ->> 'hold' is not null then
      update public.followup_tasks set due_at = now() + interval '15 minutes', outcome_notes = v_cfg ->> 'hold', updated_at = now() where id = v_task.id;
      continue;
    end if;
    select a.id, a.title, a.start_time into v_appt from public.appointments a where a.id = v_task.appointment_id;
    update public.followup_tasks set status = 'in_progress'$n$;
begin
  d := pg_get_functiondef(sig::regprocedure);
  if md5(d) = 'b5cfa7ee6972b2509adf7ea56565327d' then
    if (length(d) - length(replace(d, old1, ''))) <> length(old1) or (length(d) - length(replace(d, old2, ''))) <> length(old2) then
      raise exception 'VERSION_MISMATCH: the text this file changes is not in % exactly once', sig;
    end if;
    n := replace(replace(d, old1, new1), old2, new2);
    if md5(n) <> '9b8bb557461beb30ee463b50401ec3eb' then raise exception 'VERSION_MISMATCH: % would not be this file''s version', sig; end if;
    execute n;
  end if;
  if md5(pg_get_functiondef(sig::regprocedure)) <> '9b8bb557461beb30ee463b50401ec3eb' then
    raise exception 'VERSION_MISMATCH: % is not this file''s version', sig;
  end if;
end $$;

commit;
