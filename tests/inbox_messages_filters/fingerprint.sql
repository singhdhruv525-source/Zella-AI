-- Every filter of zella_inbox_page walked to its end as Alpha's owner: each row's kind and id in order, plus total and
-- unread_total. Printed one line per filter, so a run before and after the migration can be compared byte for byte.
-- psql -v filters="'all','unread',..."  (synthetic data only, tests/batch3/fixture.sql)
\set ON_ERROR_STOP on
begin;
create or replace function pg_temp.walk(f text) returns text language plpgsql as $$
declare cur jsonb := null; res jsonb; r jsonb; acc text := ''; pages int := 0; first jsonb;
begin
  loop
    res := public.zella_inbox_page('b3000000-0000-0000-0000-0000000000a1', f, 37, cur);
    if first is null then first := res; end if;
    for r in select * from jsonb_array_elements(res -> 'rows') loop acc := acc || (r ->> 'kind') || ':' || (r ->> 'id') || ','; end loop;
    pages := pages + 1;
    exit when res -> 'next' is null or res -> 'next' = 'null'::jsonb or pages > 200;
    cur := res -> 'next';
  end loop;
  return f || ' total=' || (first ->> 'total') || ' unread_total=' || (first ->> 'unread_total') || ' rows=' || md5(acc)
      || ' calls=' || (length(acc) - length(replace(acc, 'call:', ''))) / 5;
end $$;
grant execute on function pg_temp.walk(text) to authenticated;
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'b3000000-0000-0000-0000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);
select pg_temp.walk(f) from unnest(array[:filters]::text[]) f;
rollback;
