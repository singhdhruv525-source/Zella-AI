-- Exact rollback of sql/zella_lead_stage_unchanged.sql: restores zella_set_lead_stage as it was (every call applies its
-- side effects, even for the stage the lead already has). Safe to run twice; refuses unexpected function bodies. No data
-- or grant changes.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  fn regprocedure := 'public.zella_set_lead_stage(uuid,text,text,integer)'::regprocedure;
  source_hash text := '759433c6998b14894af7fbf19b8b9da0';
  target_hash text := 'fb66a7862606a00996c6b8a41425999b';
  source_check text := $s$if p_stage = 'lost' and nullif(trim(coalesce(p_reason, '')), '') is null then raise exception 'REASON_REQUIRED'; end if;
  -- already in this stage: nothing changes (no new conversion date, no second onboarding task, no tasks closed again)
  if c.lead_stage is not distinct from p_stage then return p_stage; end if;
$s$;
  target_check text := $t$if p_stage = 'lost' and nullif(trim(coalesce(p_reason, '')), '') is null then raise exception 'REASON_REQUIRED'; end if;
$t$;
  v_source text;
begin
  select prosrc into v_source from pg_proc where oid = fn;
  if md5(v_source) = target_hash then return; end if;
  if md5(v_source) is distinct from source_hash or md5(replace(v_source, source_check, target_check)) is distinct from target_hash then
    raise exception 'VERSION_MISMATCH: %', fn;
  end if;
  execute replace(pg_get_functiondef(fn), source_check, target_check);
end $$;
commit;
