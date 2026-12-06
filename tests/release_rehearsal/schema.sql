-- Zella Voice release rehearsal: one line per schema item, so a rollback can be compared with the state before the
-- migration, item by item. Read only: it reads catalog tables. Every schema except Postgres's own.
-- f function or procedure (md5 of its full definition) with its owner and grants; r table, view, sequence (its owner, row
-- security on and forced, grants; a sequence also names the column that owns it); c column (type, not null, default,
-- identity mode and generated kind (CodeAnt on #284), column grants); k constraint; i index; p policy; t trigger
-- (definition and enabled state); v view definition; e enum labels; n schema with its owner and grants; d default privileges;
-- j scheduled job (cron.job, when the schema has it). Grants are sorted: the same grants in another order are equal.
with ns as (
  select oid, nspname from pg_namespace where nspname !~ '^pg_' and nspname <> 'information_schema'
)
select replace(replace(x, E'\\', E'\\\\'), E'\n', E'\\n') from (
  select 'f|' || p.oid::regprocedure::text || '|' || md5(pg_get_functiondef(p.oid)) || '|owner=' || p.proowner::regrole::text
         || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(p.proacl) a), '') as x
    from pg_proc p join ns on ns.oid = p.pronamespace where p.prokind in ('f', 'p')
  union all
  select 'r|' || ns.nspname || '.' || c.relname || '|' || c.relkind::text || '|owner=' || c.relowner::regrole::text
         || '|rls=' || c.relrowsecurity || '|force=' || c.relforcerowsecurity
         || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(c.relacl) a), '')
         || case when c.relkind = 'S' then '|owned_by=' || coalesce((
              select d.refobjid::regclass::text || '.' || a.attname from pg_depend d
                join pg_attribute a on a.attrelid = d.refobjid and a.attnum = d.refobjsubid
               where d.classid = 'pg_class'::regclass and d.objid = c.oid and d.refclassid = 'pg_class'::regclass
                 and d.deptype in ('a', 'i') limit 1), '') else '' end
    from pg_class c join ns on ns.oid = c.relnamespace where c.relkind in ('r', 'p', 'v', 'm', 'S', 'f')
  union all
  select 'c|' || ns.nspname || '.' || c.relname || '.' || a.attname || '|' || format_type(a.atttypid, a.atttypmod)
         || '|notnull=' || a.attnotnull || '|default=' || coalesce(pg_get_expr(d.adbin, d.adrelid), '')
         || '|identity=' || a.attidentity::text || '|generated=' || a.attgenerated::text
         || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(a.attacl) a), '')
    from pg_attribute a join pg_class c on c.oid = a.attrelid join ns on ns.oid = c.relnamespace
    left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
   where c.relkind in ('r', 'p', 'v', 'm', 'f') and a.attnum > 0 and not a.attisdropped
  union all
  select 'k|' || coalesce(nullif(k.conrelid, 0)::regclass::text, k.contypid::regtype::text) || '.' || k.conname || '|' || pg_get_constraintdef(k.oid)
    from pg_constraint k join ns on ns.oid = k.connamespace
  union all
  select 'i|' || schemaname || '.' || indexname || '|' || indexdef from pg_indexes where schemaname in (select nspname from ns)
  union all
  select 'p|' || schemaname || '.' || tablename || '.' || policyname || '|' || permissive || '|' || array_to_string(roles, ',') || '|' || cmd
         || '|' || coalesce(qual, '') || '|' || coalesce(with_check, '')
    from pg_policies where schemaname in (select nspname from ns)
  union all
  select 't|' || t.tgrelid::regclass::text || '.' || t.tgname || '|' || pg_get_triggerdef(t.oid) || '|' || t.tgenabled::text
    from pg_trigger t join pg_class c on c.oid = t.tgrelid join ns on ns.oid = c.relnamespace where not t.tgisinternal
  union all
  select 'v|' || ns.nspname || '.' || c.relname || '|' || md5(pg_get_viewdef(c.oid))
    from pg_class c join ns on ns.oid = c.relnamespace where c.relkind in ('v', 'm')
  union all
  select 'e|' || t.oid::regtype::text || '|' || string_agg(e.enumlabel, ',' order by e.enumsortorder)
    from pg_type t join ns on ns.oid = t.typnamespace join pg_enum e on e.enumtypid = t.oid group by t.oid
  union all
  select 'n|' || nspname || '|owner=' || n.nspowner::regrole::text || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(n.nspacl) a), '') from pg_namespace n join ns using (nspname)
  union all
  select 'd|' || coalesce(ns.nspname, '*') || '|' || d.defaclobjtype::text || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(d.defaclacl) a), '')
    from pg_default_acl d left join ns on ns.oid = d.defaclnamespace
) s
order by 1;
-- scheduled jobs, where the server has the cron schema (the test stubs do): name, schedule, command md5, active
select to_regclass('cron.job') is not null as zrr_has_cron \gset
\if :zrr_has_cron
select 'j|' || jobname || '|' || schedule || '|' || md5(command) || '|active=' || active from cron.job order by 1;
\endif
