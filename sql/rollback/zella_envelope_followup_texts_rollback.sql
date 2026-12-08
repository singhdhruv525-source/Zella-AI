-- Rollback of sql/zella_envelope_followup_texts.sql. Exact: drops only what that file added (the trigger, its function,
-- the enveloped claim, the two new completion signatures, the two columns and their check) and gives the old text claim,
-- its base and the generic follow-up claim back to the service role. No existing function body was changed by that file, so none is restored. Refuses
-- (ROLLBACK_DRIFT) if any of its functions differs from that file's version, and (ROWS_CLAIMED) while any follow-up
-- task is in_progress with a claim token hash, so a rollback can never strand a live claim. Switch the Follow-up Texts
-- workflow off first and import its previous version after it (docs/admin/DEPLOY_ORDER.md). Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record; v boolean := false;
begin
  for f in select * from (values
      ('public.zella_claim_followup_texts_enveloped(integer,text[])', '3227385def10607255ccc8a2a83595fd'),
      ('public.zella_complete_followup_task(uuid,uuid,text,text,text,integer)', '2ca4ed3a95f8c300a05778e5a9fadfdd'),
      ('public.zella_skip_followup_task(uuid,uuid,text,text)', '61bca7c575f0d209e932fabb94d6f034'),
      ('public.zella_followup_envelope_guard()', 'd84173174a385b16ec578cab707d1043')) v(sig, mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.mine then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_envelope_followup_texts.sql made', f.sig;
    end if;
  end loop;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'followup_tasks' and column_name = 'claim_token_hash') then
    execute 'select exists (select 1 from public.followup_tasks where status = ''in_progress'' and claim_token_hash is not null)' into v;
  end if;
  if v then raise exception 'ROWS_CLAIMED: a follow-up text is being sent with a work envelope; switch the workflow off and let it finish first'; end if;
end $$;

drop trigger if exists zella_followup_envelope_guard on public.followup_tasks;
drop function if exists public.zella_followup_envelope_guard();
drop function if exists public.zella_claim_followup_texts_enveloped(integer,text[]);
drop function if exists public.zella_complete_followup_task(uuid,uuid,text,text,text,integer);
drop function if exists public.zella_skip_followup_task(uuid,uuid,text,text);

grant execute on function public.zella_claim_followup_texts(integer,text[]) to service_role;
grant execute on function public.zella_claim_followup_texts_base(integer,text[]) to service_role;
grant execute on function public.zella_claim_followup_tasks(integer,text[]) to service_role;

alter table public.followup_tasks drop constraint if exists followup_tasks_claim_token_hash_check;
alter table public.followup_tasks drop column if exists claim_expires_at;
alter table public.followup_tasks drop column if exists claim_token_hash;

commit;
