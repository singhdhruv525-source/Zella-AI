-- Zella Voice: knowledge gaps across businesses as counts only (owner decision AA9, 2 Dec 2026; rules TEN-8, PRV-7).
-- The design's Quality view shows where the receptionist most often can't answer. A cross-business view must never
-- carry one business's question text (it can hold its customers' details) next to another's, so:
--   zella_aiphone_knowledge_gaps(actor): businesses.view. Per industry: open gaps, how many times they were asked and
--   how many businesses have them; and the 20 businesses with the most open gaps, with their counts. No question text,
--   no suggested answer, no customer. The question text stays inside one business (its own Knowledge page).
-- Who can do what after it: any admin who can see businesses reads the counts. New function only: absent or exactly
-- this file's version, otherwise VERSION_MISMATCH. Safe to run twice.
-- Verify: tests/aiphone_knowledge_gaps/run.sh. Rollback: sql/rollback/zella_knowledge_gap_counts_rollback.sql.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_aiphone_knowledge_gaps(uuid)": "acc24e4ed4b1211f67b8f8f3f7744f66"
  }';
begin
  if to_regprocedure('public.zella_actor_can(uuid,text)') is null or to_regclass('public.knowledge_gaps') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create or replace function public.zella_aiphone_knowledge_gaps(p_actor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  return (with g as (
      select k.business_id, b.name, b.industry_id, count(*) open_gaps, sum(k.times_asked) asked
        from public.knowledge_gaps k join public.businesses b on b.id = k.business_id
       where k.status = 'open' and b.cancelled_at is null
       group by k.business_id, b.name, b.industry_id)
    select jsonb_build_object('as_of', now(),
      'open_gaps', coalesce((select sum(open_gaps) from g), 0),
      'by_industry', coalesce((select jsonb_agg(jsonb_build_object('industry_id', x.industry_id, 'industry', coalesce(i.name, 'No industry'),
                          'open_gaps', x.open_gaps, 'times_asked', x.asked, 'businesses', x.businesses) order by x.open_gaps desc, i.name)
                        from (select industry_id, sum(open_gaps) open_gaps, sum(asked) asked, count(*) businesses from g group by industry_id) x
                        left join public.industries i on i.id = x.industry_id), '[]'::jsonb),
      'top_businesses', coalesce((select jsonb_agg(jsonb_build_object('business_id', y.business_id, 'business_name', y.name,
                          'industry', (select i.name from public.industries i where i.id = y.industry_id), 'open_gaps', y.open_gaps, 'times_asked', y.asked)
                          order by y.open_gaps desc, y.asked desc, y.name)
                        from (select * from g order by open_gaps desc, asked desc, name limit 20) y), '[]'::jsonb)));
end $$;

revoke all on function public.zella_aiphone_knowledge_gaps(uuid) from public, anon, authenticated;
grant execute on function public.zella_aiphone_knowledge_gaps(uuid) to service_role;

commit;
