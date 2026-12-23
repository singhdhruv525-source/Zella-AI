-- One made up row in every table that can hold a business's data, for one business, written from the catalog, so a table
-- added tomorrow is filled too (tests/business_purge_complete/run.sh). Isolated copy only: the checks on values are
-- dropped first, because the words here are made up; the links between tables (foreign keys) are kept as production has
-- them, and every value of a link is the value its parent row has, so a delete really follows them.
set client_min_messages = warning;
-- A partition's own copy of a rule can't be dropped while its parent has it ("cannot drop inherited constraint"), and which of the
-- two the catalog lists first is chance (audit, PostgreSQL 17.6, 23 Dec 2026). So only rules nobody hands down are dropped,
-- pass after pass: dropping the parent's frees the copies.
do $$ declare c record; n int; begin
  loop n := 0;
    for c in select conrelid::regclass t, conname from pg_constraint where contype in ('c', 'x') and connamespace = 'public'::regnamespace and conparentid = 0 and coninhcount = 0 and conrelid <> 0 loop
      execute format('alter table %s drop constraint if exists %I cascade', c.t, c.conname); n := n + 1;
    end loop;
    exit when n = 0;
  end loop;
  if exists (select from pg_constraint where contype in ('c', 'x') and connamespace = 'public'::regnamespace and conrelid <> 0) then raise exception 'fill.sql: a check on values is still there'; end if;
end $$;

create schema zpf;
create table zpf.rows (tbl text, biz uuid, was text);   -- each row as it was written
create table zpf.over (tbl text, col text, biz uuid, val text);   -- a value a test chooses (biz null: for every business)

-- tables that name a business, link to one, hang from a table that does, or are matched by a purge rule
create view zpf.tables as
with recursive t as (select c.oid, c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') and not c.relispartition),
fk as (select conrelid child, confrelid parent from pg_constraint where contype = 'f' and conparentid = 0),
mine as (
  select a.attrelid oid from pg_attribute a join t on t.oid = a.attrelid where a.attnum > 0 and not a.attisdropped and a.attname ~ '(^|_)business_id$'
  union select child from fk where parent = 'public.businesses'::regclass
  union select fk.child from mine join fk on fk.parent = mine.oid)
select t.oid, t.relname::text tbl from t join mine using (oid) where t.relname <> 'businesses'
union select t.oid, t.relname::text from t where t.relname in ('business_document_cleanup', 'retention_removed_files', 'zella_text_archive', 'business_purge_notices');

create function zpf.val(p_tbl oid, p_col name, p_biz uuid, p_depth int default 0) returns text language plpgsql as $$
declare v_type regtype; v_typ text; v_len int; f record; v_seed text; v_tag char; v_elem oid; h bigint;
begin
  select o.val into v_typ from zpf.over o where 'public.' || o.tbl = 'public.' || (select relname from pg_class where oid = p_tbl) and o.col = p_col and (o.biz is null or o.biz = p_biz);
  if found then return v_typ; end if;
  if p_tbl = 'public.businesses'::regclass and p_col = 'id' then return p_biz::text; end if;
  if p_col ~ '(^|_)business_id$' then return p_biz::text; end if;
  select a.atttypid::regtype, format_type(a.atttypid, null), a.atttypmod into v_type, v_typ, v_len from pg_attribute a where a.attrelid = p_tbl and a.attname = p_col;
  if p_depth < 8 then
    -- a link: the value its parent row has (a link inside one business before any other)
    for f in select k.confrelid parent, pa.attname pcol from pg_constraint k
               cross join lateral unnest(k.conkey, k.confkey) u(c, r)
               join pg_attribute ca on ca.attrelid = k.conrelid and ca.attnum = u.c and ca.attname = p_col
               join pg_attribute pa on pa.attrelid = k.confrelid and pa.attnum = u.r
              where k.contype = 'f' and k.conrelid = p_tbl and k.conparentid = 0
                and k.confrelid <> p_tbl and k.confrelid in (select oid from zpf.tables union select 'public.businesses'::regclass::oid)
              order by cardinality(k.conkey) desc, k.conname limit 1 loop
      return zpf.val(f.parent, f.pcol, p_biz, p_depth + 1);
    end loop;
  end if;
  -- a link to something of the platform's own (an offer, a plan, a person): left empty where it may be
  if exists (select 1 from pg_attribute ca join pg_constraint k on k.conrelid = ca.attrelid and ca.attnum = any (k.conkey)
              where k.contype = 'f' and k.conrelid = p_tbl and ca.attname = p_col and not ca.attnotnull) then return null; end if;
  v_seed := p_tbl::regclass::text || '.' || p_col || '.' || p_biz; h := ('x' || substr(md5(v_seed), 1, 7))::bit(28)::int;
  select typtype, typelem into v_tag, v_elem from pg_type where oid = v_type;
  return case
    when p_tbl = to_regclass('public.zella_text_archive') and p_col = 'tbl' then 'automations'
    when p_tbl = to_regclass('public.zella_text_archive') and p_col = 'row_key' then zpf.val('public.automations'::regclass, 'id', p_biz)
    when p_tbl = to_regclass('public.business_assistants') and p_col = 'lifecycle' then 'retired'
    when p_col in ('path', 'file_path') then p_biz || '/' || h || '.pdf'
    when p_col = 'file_paths' or p_col = 'removed_paths' then '{}'
    when v_tag = 'e' then (select enumlabel from pg_enum where enumtypid = v_type order by enumsortorder limit 1)
    when v_typ = 'uuid' then md5(v_seed)::uuid::text
    when v_typ in ('text', 'character varying', 'name', 'citext') then left('w' || h || ' ' || p_col, case when v_len > 4 then v_len - 4 else 60 end)
    when v_typ = 'character' then left(h::text, greatest(v_len - 4, 1))
    when v_typ = 'numeric' and v_len > 0 then '1'
    when v_typ in ('integer', 'bigint', 'numeric', 'double precision', 'real') then h::text
    when v_typ = 'smallint' then (h % 30000)::text
    when v_typ = 'boolean' then 'true'
    when v_typ like 'timestamp%' then now()::text
    when v_typ = 'date' then current_date::text
    when v_typ like 'time%' then '10:00'
    when v_typ = 'interval' then '1 day'
    when v_typ in ('jsonb', 'json') then '{}'
    when v_typ = 'inet' then '10.0.0.1'
    when v_typ = 'bytea' then '\x00'
    when v_typ like '%range' then 'empty'
    when v_elem <> 0 then '{}' end;
end $$;

-- the tables left out, and those whose rows can't exist without one of them
create function zpf.with_dependents(p_tables text[]) returns text[] language sql stable as $$
  with recursive x as (
    select oid from zpf.tables where tbl = any (p_tables)
    union
    select k.conrelid from x join pg_constraint k on k.confrelid = x.oid and k.contype = 'f' and k.conparentid = 0
     where (select bool_and(a.attnotnull) from pg_attribute a where a.attrelid = k.conrelid and a.attnum = any (k.conkey)))
  select coalesce(array_agg(tbl), '{}') from zpf.tables join x using (oid);
$$;

create function zpf.fill(p_biz uuid, p_except text[]) returns int language plpgsql as $$
declare t record; v_cols text; v_vals text; n int := 0; v_was text; v_out text[] := zpf.with_dependents(p_except);
begin
  perform set_config('session_replication_role', 'replica', true);   -- the order of the rows doesn't matter; links are checked again on delete
  for t in select oid, tbl from zpf.tables where not (tbl = any (v_out)) order by tbl loop
    select string_agg(quote_ident(a.attname), ', ' order by a.attnum),
           string_agg(format('%L::%s', zpf.val(t.oid, a.attname, p_biz), format_type(a.atttypid, a.atttypmod)), ', ' order by a.attnum)
      into v_cols, v_vals from pg_attribute a where a.attrelid = t.oid and a.attnum > 0 and not a.attisdropped and a.attgenerated = '';
    begin
      execute format('insert into public.%1$I as x (%2$s) overriding system value values (%3$s) returning x::text', t.tbl, v_cols, v_vals) into v_was;
    exception when others then raise exception 'FILL %: %', t.tbl, sqlerrm; end;
    insert into zpf.rows values (t.tbl, p_biz, v_was); n := n + 1;
  end loop;
  perform set_config('session_replication_role', 'origin', true);
  return n;
end $$;

-- after a purge: what each filled row became ('gone', 'same', 'changed'). A kept row is found by its own values but the
-- business's id, which may have become null
create function zpf.after(p_biz uuid) returns table (tbl text, now_is text) language plpgsql as $$
declare r record; v_same boolean; v_left boolean;
begin
  for r in select * from zpf.rows where biz = p_biz order by rows.tbl loop
    execute format('select exists (select 1 from public.%1$I x where x::text = %2$L), exists (select 1 from public.%1$I x where replace(x::text, %3$L, '''') = replace(%2$L, %3$L, '''') or x::text like %4$L)',
      r.tbl, r.was, p_biz, '%' || p_biz || '%') into v_same, v_left;
    tbl := r.tbl; now_is := case when v_same then 'same' when v_left then 'changed' else 'gone' end; return next;
  end loop;
end $$;

-- one row in one table (its parents may be missing: only for a purge that is stopped by it)
create function zpf.fill_one(p_table text, p_biz uuid) returns void language plpgsql as $$
declare v_cols text; v_vals text; t oid := to_regclass('public.' || quote_ident(p_table));
begin
  select string_agg(quote_ident(a.attname), ', ' order by a.attnum), string_agg(format('%L::%s', zpf.val(t, a.attname, p_biz), format_type(a.atttypid, a.atttypmod)), ', ' order by a.attnum)
    into v_cols, v_vals from pg_attribute a where a.attrelid = t and a.attnum > 0 and not a.attisdropped and a.attgenerated = '';
  perform set_config('session_replication_role', 'replica', true);
  execute format('insert into public.%I (%s) overriding system value values (%s)', p_table, v_cols, v_vals);
  perform set_config('session_replication_role', 'origin', true);
end $$;
