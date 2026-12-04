-- Restores the exact pre-fix zella_export_rows definition. Keep the export worker disabled after rollback:
-- the old definition allows sensitive call summaries in call_insights and callbacks to be exported.
begin;

lock table public.business_export_jobs in share row exclusive mode;

do $$
declare
  f regprocedure := to_regprocedure('public.zella_export_rows(uuid,uuid,text,text,integer)');
  old_fragment text := $old$      if public.zella_sensitive_industry(j.business_id) then v_drop := v_drop || array['transcript', 'summary']; end if;$old$;
  new_fragment text := $new$    end if;
    if p_table in ('calls', 'call_insights', 'callbacks') and public.zella_sensitive_industry(j.business_id) then
      v_drop := v_drop || case when p_table = 'calls' then array['transcript', 'summary'] else array['summary'] end;$new$;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: zella_export_rows is missing'; end if;
  if md5(pg_get_functiondef(f)) = '4adac74824a52691f0c50d87b4109dbb' then return; end if;
  if md5(pg_get_functiondef(f)) <> '2f538869e762700c1551b244852e0f43' then
    raise exception 'ROLLBACK_DRIFT: unexpected zella_export_rows definition';
  end if;
  if exists (
    select 1 from public.business_export_jobs j
    where (j.business_id is null or public.zella_sensitive_industry(j.business_id))
      and (j.status = 'running' or (j.status = 'approved' and j.started_at is not null))
  ) then
    raise exception 'EXPORT_IN_PROGRESS: retire affected unfinished exports before rollback';
  end if;
  execute replace(pg_get_functiondef(f), new_fragment, old_fragment);
  if md5(pg_get_functiondef(f)) <> '4adac74824a52691f0c50d87b4109dbb' then
    raise exception 'ROLLBACK_DRIFT: zella_export_rows was not restored exactly';
  end if;
end $$;

commit;
