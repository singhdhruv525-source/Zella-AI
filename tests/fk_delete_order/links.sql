-- For every link with a second, same-business key: one parent, one child pointing at it, and what the database does. Each link is tried in a
-- subtransaction that is undone. The rows are bare (their other keys are left out, CHECK and NOT NULL are lifted, the app's own triggers are
-- off), so only the two keys under test decide. Prints one line per link: <child>.<column> delete=<...> cross=<...>
--   delete: removed (the child went), cleared (its link is empty, its business kept), or the error and the key that raised it
--   cross:  the key that refuses a child of another business, and "at once" when that is before the transaction's end
create or replace function pg_temp.val(t regtype, n int) returns text language sql as $$
  select case t::text when 'uuid' then format('%L::uuid', lpad(n::text, 32, '0')) when 'date' then 'current_date' when 'boolean' then 'false' when 'jsonb' then '''{}''::jsonb'
    when 'integer' then n::text when 'bigint' then n::text when 'smallint' then '1' when 'numeric' then n::text when 'timestamp with time zone' then 'now()' else format('%L::%s', n, t) end $$;
create or replace function pg_temp.put(p_t regclass, p_set jsonb, n int) returns void language plpgsql as $$
declare cols text; vals text;
begin   -- the columns given, and a value for every primary key column that has none
  select string_agg(quote_ident(a.attname), ','), string_agg(case when p_set ? a.attname then format('%L::%s', p_set ->> a.attname, a.atttypid::regtype) else pg_temp.val(a.atttypid::regtype, n) end, ',') into cols, vals
    from pg_attribute a where a.attrelid = p_t and a.attnum > 0 and not a.attisdropped and a.attgenerated = '' and (p_set ? a.attname
      or exists (select 1 from pg_index i where i.indrelid = p_t and i.indisprimary and a.attnum = any(i.indkey)));
  execute format('insert into %s (%s) overriding system value values (%s)', p_t, cols, vals);
end $$;
create or replace function pg_temp.bare(p_t regclass) returns void language plpgsql as $$
declare c record;
begin
  execute format('alter table %s disable trigger user', p_t);
  for c in select conname from pg_constraint where conrelid = p_t and contype = 'c' and conparentid = 0 loop execute format('alter table %s drop constraint if exists %I', p_t, c.conname); end loop;
  for c in select attname from pg_attribute a where attrelid = p_t and attnum > 0 and attnotnull and not attisdropped and attidentity = ''
              and not exists (select 1 from pg_index i where i.indrelid = p_t and i.indisprimary and a.attnum = any(i.indkey)) loop
    execute format('alter table %s alter column %I drop not null', p_t, c.attname); end loop;
end $$;
create or replace function pg_temp.links() returns setof text language plpgsql as $$
declare k record; r record; v_del text; v_cross text; v_c text; v_n bigint; v_val text; v_link jsonb; v_con text;
        a constant text := '00000000-0000-0000-0000-0000000000aa'; b constant text := '00000000-0000-0000-0000-0000000000bb';
begin
  for k in select f.conrelid::regclass child, f.confrelid::regclass parent, ca.attname col, pa.attname pcol, pa.atttypid::regtype typ
             from pg_constraint f join pg_constraint s on s.conrelid = f.conrelid and s.confrelid = f.confrelid and s.contype = 'f' and s.conkey @> f.conkey and cardinality(s.conkey) = 2
             join pg_attribute ca on ca.attrelid = f.conrelid and ca.attnum = f.conkey[1] join pg_attribute pa on pa.attrelid = f.confrelid and pa.attnum = f.confkey[1]
            where f.contype = 'f' and f.connamespace = 'public'::regnamespace and cardinality(f.conkey) = 1 and f.conparentid = 0 and s.conparentid = 0 and ca.attname <> 'business_id' order by 1, 3 loop
    v_val := case k.typ::text when 'uuid' then lpad('77', 32, '0')::uuid::text else '77' end;
    begin
      perform pg_temp.bare(k.child); if k.parent <> k.child then perform pg_temp.bare(k.parent); end if;
      for r in select f.conrelid::regclass t, f.conname from pg_constraint f where f.contype = 'f' and f.conparentid = 0 and f.conrelid = k.child
                  and not (f.confrelid = k.parent and (select attnum from pg_attribute where attrelid = k.child and attname = k.col) = any(f.conkey)) loop
        execute format('alter table %s drop constraint %I', r.t, r.conname); end loop;
      set local session_replication_role = replica;
      perform pg_temp.put(k.parent, jsonb_build_object('business_id', a, k.pcol, v_val), 77);
      perform pg_temp.put(k.child, jsonb_build_object('business_id', a, k.col, v_val), 78);
      set local session_replication_role = origin;
      begin
        execute format('delete from %s where %I = $1::%s', k.parent, k.pcol, k.typ) using v_val;
        execute format('select count(*), max(%I::text) from %s where business_id = $1', k.col, k.child) into v_n, v_c using a::uuid;
        v_del := case when v_n = 0 then 'removed' when v_n = 1 and v_c is null then 'cleared' else format('%s left, link %s', v_n, v_c) end;
      exception when others then get stacked diagnostics v_con = constraint_name; v_del := sqlstate || ' ' || v_con; end;
      -- another business's child: moving the good one there checks the same key, and nothing else about the row
      begin
        execute format('update %s set business_id = $1 where business_id = $2 and %I is not null', k.child, k.col) using b::uuid, a::uuid;
        get diagnostics v_n = row_count;
        if v_n = 0 then   -- the delete above removed it: put the pair back
          set local session_replication_role = replica;
          execute format('delete from %s where business_id = $1', k.child) using a::uuid;
          perform pg_temp.put(k.parent, jsonb_build_object('business_id', a, k.pcol, v_val), 77);
          perform pg_temp.put(k.child, jsonb_build_object('business_id', a, k.col, v_val), 79);
          set local session_replication_role = origin;
          execute format('update %s set business_id = $1 where business_id = $2 and %I is not null', k.child, k.col) using b::uuid, a::uuid;
        end if;
        v_cross := 'ACCEPTED';
      exception when others then get stacked diagnostics v_con = constraint_name; v_cross := sqlstate || ' ' || v_con || ' at once'; end;
      raise exception 'zz_undo';
    exception when others then if sqlerrm <> 'zz_undo' then v_del := 'NOT TESTED: ' || sqlerrm; v_cross := '?'; end if; end;
    return next format('%s.%s delete=%s cross=%s', k.child, k.col, v_del, v_cross);
  end loop;
end $$;
begin; select * from pg_temp.links(); rollback;
