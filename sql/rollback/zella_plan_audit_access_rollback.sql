-- Exact inverse of sql/zella_plan_audit_access.sql. Reopens direct reads of billing.plan_saved.
begin;
do $$
declare p record;
begin
  select * into p from pg_policies where schemaname = 'public' and tablename = 'audit_logs'
    and policyname = 'zella_audit_hide_plan_saves';
  if not found then return; end if;
  if p.permissive <> 'RESTRICTIVE' or p.cmd <> 'SELECT' or p.roles <> array['authenticated'::name]
    or p.qual is distinct from $qual$(action <> 'billing.plan_saved'::text)$qual$ then
    raise exception 'ROLLBACK_DRIFT: zella_audit_hide_plan_saves has changed';
  end if;
  drop policy zella_audit_hide_plan_saves on public.audit_logs;
end $$;
commit;
