-- Exact rollback of sql/zella_export_admin_reasons.sql: the name leaves zella_export_left_out() again; anything another file added stays.
-- The table is then in neither list and still not exported. ROLLBACK_DRIFT, nothing changed, when the name is there in another way.
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare
  sig constant text := 'public.zella_export_left_out()';
  v_after constant text := $t$'signup_provision_jobs',$t$; v_mine constant text := $t$'signup_provision_jobs', 'staff_invitation_admin_reasons',$t$;
  d text := pg_get_functiondef(to_regprocedure('public.zella_export_left_out()')); v_new text;
begin
  if d is null then raise exception 'ROLLBACK_DRIFT: % is missing', sig; end if;
  if position('staff_invitation_admin_reasons' in d) = 0 then return; end if;   -- rolled back already
  v_new := replace(d, v_mine, v_after);
  if (length(d) - length(replace(d, v_mine, ''))) / length(v_mine) <> 1 or position('staff_invitation_admin_reasons' in v_new) > 0 then
    raise exception 'ROLLBACK_DRIFT: % names the table in another way than that file wrote', sig;
  end if;
  execute v_new;
end $do$;
commit;
