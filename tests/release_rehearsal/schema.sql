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
-- Catalog properties a rollback could change unseen (CodeAnt P2s on #284 and the coordinator's audit, closed together):
-- a partitioned table's key and strategy, a relation's access method and tablespace (r); every type's owner and grants,
-- enums included (y, e); a column's storage, compression, statistics target and options (c); which index a table is
-- clustered on and which is its replica identity (i); comments on every object (m); rules (u); event triggers (g);
-- publications and their tables and schemas (b); extended statistics (z); extensions (x); collations, operators,
-- operator classes and families, casts, conversions, text search objects, languages, access methods, transforms,
-- foreign data wrappers and servers, with their owners and grants where they have them (o; a user mapping's options
-- are never read, they can hold a password, NN-2); security labels (l); this database's owner, grants and settings and
-- the settings of every role in it (D, w); and the Supabase roles' attributes, memberships and settings (a; only those
-- roles: others on the shared test server come and go with other suites).
-- And (the coordinator's round after the backend specialist's review of #284): internal triggers (T: a foreign key's
-- checks, by table, constraint, function and type, with their enabled state, so DISABLE TRIGGER ALL is seen);
-- aggregates (A: signature, owner, grants and their pg_aggregate definition; pg_get_functiondef refuses them) and
-- window functions (f, by their definition); a materialized view's populated state, a table's TOAST options and a
-- foreign table's options (r); foreign data wrapper and server options (o); grants on built-in objects that differ
-- from their initial ones in pg_init_privs (P); large objects' owners and grants (L); this database's comment,
-- template flag and allowed connections (D) and the Supabase roles' comments (a). A scheduled job is named by its id
-- when it has no name, with its user and database (j). Sequence values are compared by run.sh's rows() (seq: lines;
-- a rollback that leaves them changed shows at the second apply). tests/release_rehearsal/test.sh has a fixture per
-- property (catalog_drift, catalog_drift2, seq_rollback), except two: allowed connections, which Postgres refuses to
-- turn off for the database a session is in (db_noconn: the apply fails), and the Supabase roles' comments, which are
-- server wide and never changed by a test (checked read only).
with ns as (
  select oid, nspname from pg_namespace where nspname !~ '^pg_' and nspname <> 'information_schema'
)
select replace(replace(x, E'\\', E'\\\\'), E'\n', E'\\n') from (
  select 'f|' || p.oid::regprocedure::text || '|' || md5(pg_get_functiondef(p.oid)) || '|owner=' || p.proowner::regrole::text
         || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(p.proacl) a), '') as x
    from pg_proc p join ns on ns.oid = p.pronamespace where p.prokind in ('f', 'p', 'w')
  union all
  -- aggregates: pg_get_functiondef refuses them, so their definition is read from pg_aggregate
  select 'A|' || p.oid::regprocedure::text || '|owner=' || p.proowner::regrole::text
         || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(p.proacl) a), '')
         || '|' || md5(concat_ws('|', g.aggkind, g.aggnumdirectargs, g.aggtransfn::regprocedure, nullif(g.aggfinalfn, 0)::regprocedure,
                   nullif(g.aggcombinefn, 0)::regprocedure, nullif(g.aggserialfn, 0)::regprocedure, nullif(g.aggdeserialfn, 0)::regprocedure,
                   nullif(g.aggmtransfn, 0)::regprocedure, nullif(g.aggminvtransfn, 0)::regprocedure, nullif(g.aggmfinalfn, 0)::regprocedure,
                   g.aggfinalextra, g.aggmfinalextra, g.aggfinalmodify, g.aggmfinalmodify, nullif(g.aggsortop, 0)::regoperator,
                   g.aggtranstype::regtype, g.aggtransspace, nullif(g.aggmtranstype, 0)::regtype, g.aggmtransspace, g.agginitval, g.aggminitval,
                   p.proparallel, p.prosecdef, p.proleakproof, p.proisstrict))
    from pg_proc p join ns on ns.oid = p.pronamespace join pg_aggregate g on g.aggfnoid = p.oid where p.prokind = 'a'
  union all
  select 'r|' || ns.nspname || '.' || c.relname || '|' || c.relkind::text || '|owner=' || c.relowner::regrole::text
         || '|rls=' || c.relrowsecurity || '|force=' || c.relforcerowsecurity
         || '|persistence=' || c.relpersistence::text || '|replident=' || c.relreplident::text
         || '|options=' || coalesce(array_to_string(array(select o from unnest(c.reloptions) o order by o), ','), '')
         || '|partkey=' || coalesce(pg_get_partkeydef(c.oid), '')
         || '|populated=' || c.relispopulated
         || '|toastoptions=' || coalesce((select array_to_string(array(select o from unnest(tc.reloptions) o order by o), ',') from pg_class tc where tc.oid = c.reltoastrelid), '')
         || coalesce((select '|ftoptions=' || coalesce(array_to_string(array(select o from unnest(ft.ftoptions) o order by o), ','), '')
                             || '|server=' || (select fs.srvname from pg_foreign_server fs where fs.oid = ft.ftserver)
                        from pg_foreign_table ft where ft.ftrelid = c.oid), '')
         || '|am=' || coalesce((select m.amname::text from pg_am m where m.oid = c.relam), '')
         || '|tablespace=' || coalesce((select ts.spcname::text from pg_tablespace ts where ts.oid = c.reltablespace), '')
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
         || '|storage=' || a.attstorage::text || '|compression=' || a.attcompression::text
         || '|stattarget=' || coalesce(a.attstattarget::text, '')
         -- pg_attver is a stamp newer Postgres minors (16.16) put on every column they create, a new number each time: a column
         -- dropped and made again always differs in it, so only that it is there counts. Every other option is compared in full
         || '|options=' || coalesce(array_to_string(array(select regexp_replace(o, '^pg_attver=.*$', 'pg_attver') from unnest(a.attoptions) o order by 1), ','), '')
         || '|fdwoptions=' || coalesce(array_to_string(array(select o from unnest(a.attfdwoptions) o order by o), ','), '')
         || '|' || coalesce((select string_agg(x::text, ',' order by x::text) from unnest(a.attacl) x), '')
    from pg_attribute a join pg_class c on c.oid = a.attrelid join ns on ns.oid = c.relnamespace
    left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
   where c.relkind in ('r', 'p', 'v', 'm', 'f') and a.attnum > 0 and not a.attisdropped
  union all
  select 'k|' || coalesce(nullif(k.conrelid, 0)::regclass::text, k.contypid::regtype::text) || '.' || k.conname || '|' || pg_get_constraintdef(k.oid)
    from pg_constraint k join ns on ns.oid = k.connamespace
  union all
  select 'i|' || x.schemaname || '.' || x.indexname || '|' || x.indexdef || '|valid=' || i.indisvalid
         || '|clustered=' || i.indisclustered || '|replident=' || i.indisreplident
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
  -- internal triggers (a foreign key's checks): their names carry OIDs, so each is named by its table, its constraint
  -- (after the constraint's own table, so a kept table's foreign key triggers on the table it references are its own),
  -- its function and its type; the enabled state is what DISABLE TRIGGER ALL changes (TEN-5, NN-6)
  select 'T|' || t.tgrelid::regclass::text || '|' || coalesce(k.conrelid::regclass::text || '.' || k.conname, '') || '|' || t.tgfoid::regproc::text || '|type=' || t.tgtype
         || '|' || t.tgenabled::text
    from pg_trigger t join pg_class c on c.oid = t.tgrelid join ns on ns.oid = c.relnamespace
    left join pg_constraint k on k.oid = t.tgconstraint where t.tgisinternal
  union all
  select 'v|' || ns.nspname || '.' || c.relname || '|' || md5(pg_get_viewdef(c.oid))
    from pg_class c join ns on ns.oid = c.relnamespace where c.relkind in ('v', 'm')
  union all
  select 'y|' || ns.nspname || '.' || t.typname || '|' || case t.typtype when 'd' then 'domain' when 'c' then 'composite' when 'r' then 'range'
           when 'm' then 'multirange' when 'b' then 'base' else t.typtype::text end || '|owner=' || t.typowner::regrole::text
         || '|acl=' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(t.typacl) a), '')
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
  select 'e|' || t.oid::regtype::text || '|owner=' || t.typowner::regrole::text
         || '|acl=' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(t.typacl) a), '')
         || '|' || string_agg(e.enumlabel, ',' order by e.enumsortorder)
    from pg_type t join ns on ns.oid = t.typnamespace join pg_enum e on e.enumtypid = t.oid group by t.oid, t.typowner, t.typacl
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
  union all
  -- comments on every object made after initdb (catalog objects are left out by their OID)
  select 'm|' || pg_describe_object(d.classoid, d.objoid, d.objsubid) || '|' || md5(d.description)
    from pg_description d where d.objoid >= 16384
  union all
  select 'u|' || r.ev_class::regclass::text || '.' || r.rulename || '|' || md5(pg_get_ruledef(r.oid)) || '|enabled=' || r.ev_enabled::text
    from pg_rewrite r join pg_class c on c.oid = r.ev_class join ns on ns.oid = c.relnamespace where r.rulename <> '_RETURN'
  union all
  select 'g|' || e.evtname || '|' || e.evtevent || '|owner=' || e.evtowner::regrole::text || '|' || e.evtfoid::regprocedure::text
         || '|enabled=' || e.evtenabled::text || '|tags=' || coalesce(array_to_string(array(select x from unnest(e.evttags) x order by x), ','), '')
    from pg_event_trigger e
  union all
  select 'b|' || p.pubname || '|owner=' || p.pubowner::regrole::text || '|all=' || p.puballtables || '|ins=' || p.pubinsert || '|upd=' || p.pubupdate
         || '|del=' || p.pubdelete || '|trunc=' || p.pubtruncate || '|viaroot=' || p.pubviaroot
    from pg_publication p
  union all
  select 'b|' || p.pubname || '|table=' || r.prrelid::regclass::text || '|where=' || coalesce(pg_get_expr(r.prqual, r.prrelid), '')
         || '|columns=' || coalesce(r.prattrs::text, '')
    from pg_publication_rel r join pg_publication p on p.oid = r.prpubid
  union all
  select 'b|' || p.pubname || '|schema=' || n.nspname
    from pg_publication_namespace pn join pg_publication p on p.oid = pn.pnpubid join pg_namespace n on n.oid = pn.pnnspid
  union all
  select 'z|' || ns.nspname || '.' || x.stxname || '|' || pg_get_statisticsobjdef(x.oid) || '|owner=' || x.stxowner::regrole::text
         || '|stattarget=' || coalesce(x.stxstattarget::text, '')
    from pg_statistic_ext x join ns on ns.oid = x.stxnamespace
  union all
  select 'x|' || e.extname || '|' || e.extversion || '|schema=' || e.extnamespace::regnamespace::text || '|owner=' || e.extowner::regrole::text
         || '|relocatable=' || e.extrelocatable
    from pg_extension e
  union all
  -- other objects made after initdb, with their owners and grants where they have them
  select 'o|' || pg_describe_object('pg_collation'::regclass, c.oid, 0) || '|owner=' || c.collowner::regrole::text
         || '|' || md5(concat_ws(',', c.collprovider, c.collisdeterministic, c.collencoding, c.collcollate, c.collctype, coalesce(to_jsonb(c) ->> 'colllocale', to_jsonb(c) ->> 'colliculocale'), c.collicurules))
    from pg_collation c where c.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_operator'::regclass, o.oid, 0) || '|owner=' || o.oprowner::regrole::text || '|' || o.oprcode::text from pg_operator o where o.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_opclass'::regclass, o.oid, 0) || '|owner=' || o.opcowner::regrole::text || '|default=' || o.opcdefault from pg_opclass o where o.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_opfamily'::regclass, o.oid, 0) || '|owner=' || o.opfowner::regrole::text from pg_opfamily o where o.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_cast'::regclass, k.oid, 0) || '|' || k.castcontext::text || '|' || k.castmethod::text || '|' || case when k.castfunc = 0 then '' else k.castfunc::regprocedure::text end from pg_cast k where k.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_conversion'::regclass, v.oid, 0) || '|owner=' || v.conowner::regrole::text || '|default=' || v.condefault from pg_conversion v where v.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_ts_config'::regclass, t.oid, 0) || '|owner=' || t.cfgowner::regrole::text from pg_ts_config t where t.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_ts_dict'::regclass, t.oid, 0) || '|owner=' || t.dictowner::regrole::text || '|' || md5(coalesce(t.dictinitoption, '')) from pg_ts_dict t where t.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_ts_parser'::regclass, t.oid, 0) from pg_ts_parser t where t.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_ts_template'::regclass, t.oid, 0) from pg_ts_template t where t.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_language'::regclass, l.oid, 0) || '|owner=' || l.lanowner::regrole::text || '|trusted=' || l.lanpltrusted
         || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(l.lanacl) a), '') from pg_language l where l.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_am'::regclass, m.oid, 0) || '|' || m.amhandler::text from pg_am m where m.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_transform'::regclass, t.oid, 0) from pg_transform t where t.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_foreign_data_wrapper'::regclass, w.oid, 0) || '|owner=' || w.fdwowner::regrole::text
         || '|options=' || coalesce(array_to_string(array(select o from unnest(w.fdwoptions) o order by o), ','), '')
         || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(w.fdwacl) a), '') from pg_foreign_data_wrapper w where w.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_foreign_server'::regclass, f.oid, 0) || '|owner=' || f.srvowner::regrole::text
         || '|options=' || coalesce(array_to_string(array(select o from unnest(f.srvoptions) o order by o), ','), '')
         || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(f.srvacl) a), '') from pg_foreign_server f where f.oid >= 16384
  union all select 'o|' || pg_describe_object('pg_user_mapping'::regclass, u.oid, 0) from pg_user_mapping u where u.oid >= 16384
  union all
  select 'l|' || pg_describe_object(l.classoid, l.objoid, l.objsubid) || '|' || l.provider || '|' || md5(l.label) from pg_seclabel l where l.objoid >= 16384
  union all
  -- this database: owner, grants (CONNECT, TEMP, CREATE), connection limit
  select 'D|owner=' || d.datdba::regrole::text || '|connlimit=' || d.datconnlimit || '|template=' || d.datistemplate
         || '|allowconn=' || d.datallowconn || '|comment=' || coalesce(md5(shobj_description(d.oid, 'pg_database')), '') || '|'
         || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(d.datacl) a), '')
    from pg_database d where d.datname = current_database()
  union all
  -- settings for this database or a role in it, and a Supabase role's own settings (ALTER DATABASE / ALTER ROLE ... SET)
  select 'w|' || case when s.setrole = 0 then '*' else s.setrole::regrole::text end || '|' || case when s.setdatabase = 0 then '*' else 'this' end
         || '|' || array_to_string(array(select x from unnest(s.setconfig) x order by x), ',')
    from pg_db_role_setting s
   where s.setdatabase = (select oid from pg_database where datname = current_database())
      or (s.setdatabase = 0 and s.setrole in (select oid from pg_roles where rolname in ('anon', 'authenticated', 'service_role', 'authenticator', 'supabase_auth_admin')))
  union all
  -- the Supabase roles (the ones the app's grants and policies name): attributes, never the password, and memberships
  select 'a|' || r.rolname || '|super=' || r.rolsuper || '|inherit=' || r.rolinherit || '|createrole=' || r.rolcreaterole || '|createdb=' || r.rolcreatedb
         || '|login=' || r.rolcanlogin || '|replication=' || r.rolreplication || '|bypassrls=' || r.rolbypassrls || '|connlimit=' || r.rolconnlimit
         || '|comment=' || coalesce(md5(shobj_description(r.oid, 'pg_authid')), '')
    from pg_roles r where r.rolname in ('anon', 'authenticated', 'service_role', 'authenticator', 'supabase_auth_admin')
  union all
  select 'a|' || m.member::regrole::text || '|member_of=' || m.roleid::regrole::text || '|admin=' || m.admin_option || '|inherit=' || m.inherit_option || '|set=' || m.set_option
    from pg_auth_members m
   where m.member in (select oid from pg_roles where rolname in ('anon', 'authenticated', 'service_role', 'authenticator', 'supabase_auth_admin'))
      or m.roleid in (select oid from pg_roles where rolname in ('anon', 'authenticated', 'service_role', 'authenticator', 'supabase_auth_admin'))
  union all
  -- grants on built-in objects that differ from their initial grants (pg_init_privs), so a GRANT on, say, a pg_catalog
  -- function is seen while the built-in defaults stay out of the lines
  select 'P|' || pg_describe_object(x.classoid, x.objoid, x.objsubid) || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(x.acl) a), '')
    from (
      select 'pg_proc'::regclass as classoid, p.oid as objoid, 0 as objsubid, p.proacl as acl from pg_proc p where p.oid < 16384
      union all select 'pg_class'::regclass, c.oid, 0, c.relacl from pg_class c where c.oid < 16384
      union all select 'pg_class'::regclass, a.attrelid, a.attnum::int, a.attacl from pg_attribute a where a.attrelid < 16384 and a.attnum > 0
      union all select 'pg_namespace'::regclass, n.oid, 0, n.nspacl from pg_namespace n where n.oid < 16384
      union all select 'pg_type'::regclass, t.oid, 0, t.typacl from pg_type t where t.oid < 16384
      union all select 'pg_language'::regclass, l.oid, 0, l.lanacl from pg_language l where l.oid < 16384
      union all select 'pg_foreign_data_wrapper'::regclass, w.oid, 0, w.fdwacl from pg_foreign_data_wrapper w where w.oid < 16384
    ) x
    left join pg_init_privs i on i.classoid = x.classoid and i.objoid = x.objoid and i.objsubid = x.objsubid and i.privtype = 'i'
   where x.acl is distinct from i.initprivs and not (x.acl is null and i.initprivs is null)
  union all
  -- large objects: owner and grants (never their contents)
  select 'L|' || m.oid || '|owner=' || m.lomowner::regrole::text || '|' || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(m.lomacl) a), '')
    from pg_largeobject_metadata m
) s
order by 1;
-- scheduled jobs, where the server has the cron schema (the test stubs do): name, schedule, command md5, active
select to_regclass('cron.job') is not null as zrr_has_cron \gset
\if :zrr_has_cron
-- (read through to_jsonb, so a cron.job without the user or database columns, as the test stubs', still reads)
select 'j|' || coalesce(j.jobname, 'id:' || j.jobid) || '|' || j.schedule || '|' || md5(j.command) || '|active=' || j.active
       || '|user=' || coalesce(to_jsonb(j) ->> 'username', '') || '|database=' || coalesce(to_jsonb(j) ->> 'database', '') from cron.job j order by 1;
\endif
