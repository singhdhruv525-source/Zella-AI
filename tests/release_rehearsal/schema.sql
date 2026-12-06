-- Zella Voice release rehearsal: one line per schema item, so a rollback can be compared with the state before the
-- migration, item by item. Read only: it reads catalog tables. Every schema except Postgres's own.
-- f function or procedure (md5 of its full definition) with its owner and grants; r table, view, sequence (its owner, row
-- security on and forced, grants; a sequence also names the column that owns it); c column (type, not null, default,
-- identity mode and generated kind (CodeAnt on #284), column grants); k constraint; i index; p policy; t trigger
-- (definition and enabled state); v view definition; e enum labels; n schema with its owner and grants; d default privileges;
-- j scheduled job (cron.job, when the schema has it). Grants are sorted: the same grants in another order are equal.
-- Settings that change behaviour without changing a definition's text are compared too (CodeAnt P2 on #284): a
-- sequence's type, start, increment, minimum, maximum, cache and cycle (s); a relation's persistence (unlogged),
-- options (a view's security_invoker or security_barrier, a table's storage options) and replica identity (r); a
-- column's collation (c); an index's validity (i). Function volatility, security definer and search_path are in its
-- definition's md5; constraint text, defaults, identity, generated columns, trigger state, row security and policy text
-- were compared already. Every user-defined type is compared with its definition (y; CodeAnt P2 on #284): a domain's
-- base type, not null, default and collation (its checks are k lines), a composite type's attributes, a range's subtype,
-- collation and functions, a multirange's range, a base type's input and output functions; enum labels stay e lines.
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
         || '|persistence=' || c.relpersistence::text || '|replident=' || c.relreplident::text
         || '|options=' || coalesce(array_to_string(array(select o from unnest(c.reloptions) o order by o), ','), '')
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
         || '|collation=' || case when a.attcollation = 0 then '' else a.attcollation::regcollation::text end
         || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(a.attacl) a), '')
    from pg_attribute a join pg_class c on c.oid = a.attrelid join ns on ns.oid = c.relnamespace
    left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
   where c.relkind in ('r', 'p', 'v', 'm', 'f') and a.attnum > 0 and not a.attisdropped
  union all
  select 'k|' || coalesce(nullif(k.conrelid, 0)::regclass::text, k.contypid::regtype::text) || '.' || k.conname || '|' || pg_get_constraintdef(k.oid)
    from pg_constraint k join ns on ns.oid = k.connamespace
  union all
  select 'i|' || x.schemaname || '.' || x.indexname || '|' || x.indexdef || '|valid=' || i.indisvalid
    from pg_indexes x join pg_class ic on ic.relname = x.indexname join pg_namespace inn on inn.oid = ic.relnamespace and inn.nspname = x.schemaname
    join pg_index i on i.indexrelid = ic.oid where x.schemaname in (select nspname from ns)
  union all
  select 's|' || ns.nspname || '.' || c.relname || '|type=' || format_type(q.seqtypid, null) || '|start=' || q.seqstart
         || '|increment=' || q.seqincrement || '|min=' || q.seqmin || '|max=' || q.seqmax || '|cache=' || q.seqcache || '|cycle=' || q.seqcycle
         || '|owned_by=' || coalesce((
              select d.refobjid::regclass::text || '.' || a.attname from pg_depend d
                join pg_attribute a on a.attrelid = d.refobjid and a.attnum = d.refobjsubid
               where d.classid = 'pg_class'::regclass and d.objid = c.oid and d.refclassid = 'pg_class'::regclass
                 and d.deptype in ('a', 'i') limit 1), '')
    from pg_sequence q join pg_class c on c.oid = q.seqrelid join ns on ns.oid = c.relnamespace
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
  select 'y|' || ns.nspname || '.' || t.typname || '|' || case t.typtype when 'd' then 'domain' when 'c' then 'composite' when 'r' then 'range'
           when 'm' then 'multirange' when 'b' then 'base' else t.typtype::text end || '|owner=' || t.typowner::regrole::text
         || case t.typtype
              when 'd' then '|base=' || format_type(t.typbasetype, t.typtypmod) || '|notnull=' || t.typnotnull
                            || '|default=' || coalesce(t.typdefault, '') || '|collation=' || case when t.typcollation = 0 then '' else t.typcollation::regcollation::text end
              when 'c' then '|attributes=' || coalesce((select string_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod), ',' order by a.attnum)
                                                          from pg_attribute a where a.attrelid = t.typrelid and a.attnum > 0 and not a.attisdropped), '')
              when 'r' then (select '|subtype=' || format_type(r.rngsubtype, null) || '|collation=' || case when r.rngcollation = 0 then '' else r.rngcollation::regcollation::text end
                                    || '|canonical=' || r.rngcanonical::text || '|subdiff=' || r.rngsubdiff::text from pg_range r where r.rngtypid = t.oid)
              when 'm' then (select '|range=' || r.rngtypid::regtype::text from pg_range r where r.rngmultitypid = t.oid)
              when 'b' then '|input=' || t.typinput::text || '|output=' || t.typoutput::text
              else '' end
    from pg_type t join ns on ns.oid = t.typnamespace
   where t.typtype in ('d', 'c', 'r', 'm', 'b')
     and (t.typtype <> 'c' or (select c.relkind from pg_class c where c.oid = t.typrelid) = 'c')   -- not a table's row type
     and not (t.typtype = 'b' and t.typcategory = 'A')                                           -- not an array type
  union all
  select 'e|' || t.oid::regtype::text || '|' || string_agg(e.enumlabel, ',' order by e.enumsortorder)
    from pg_type t join ns on ns.oid = t.typnamespace join pg_enum e on e.enumtypid = t.oid group by t.oid
  union all
  select 'n|' || nspname || '|owner=' || n.nspowner::regrole::text || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(n.nspacl) a), '') from pg_namespace n join ns using (nspname)
  union all
  -- default privileges: whose (defaclrole), where, for what kind of object, and what (CodeAnt P2 on #284: two roles'
  -- empty default ACLs read the same without the role)
  select 'd|' || coalesce(ns.nspname, '*') || '|' || d.defaclobjtype::text || '|role=' || d.defaclrole::regrole::text || '|'
         || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(d.defaclacl) a), '')
    from pg_default_acl d left join ns on ns.oid = d.defaclnamespace
  union all
  -- inheritance and partitions (CodeAnt P2 on #284): each child with its parent, and a partition's bound, so a table a
  -- rollback leaves attached (or a bound it changes) is seen
  select 'i|' || cn.nspname || '.' || c.relname || '|' || pn.nspname || '.' || p.relname || '|' || coalesce(pg_get_expr(c.relpartbound, c.oid), 'inherits')
    from pg_inherits i join pg_class c on c.oid = i.inhrelid join pg_namespace cn on cn.oid = c.relnamespace
    join pg_class p on p.oid = i.inhparent join pg_namespace pn on pn.oid = p.relnamespace
   where cn.nspname in (select nspname from ns)
) s
order by 1;
-- scheduled jobs, where the server has the cron schema (the test stubs do): name, schedule, command md5, active
select to_regclass('cron.job') is not null as zrr_has_cron \gset
\if :zrr_has_cron
select 'j|' || jobname || '|' || schedule || '|' || md5(command) || '|active=' || active from cron.job order by 1;
\endif
