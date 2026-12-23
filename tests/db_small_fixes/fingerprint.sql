-- Everything zella_db_small_fixes.sql may change, as one line: calls_view's options, zella_module_on's body, the
-- freeze note's settings, every zella_ function's execute rights for anon / authenticated / service_role and its exact grant list (order included), every
-- policy's text, every index name, and whether the record table exists.
select md5(concat_ws('|',
  (select array_to_string(reloptions, ',') from pg_class where oid = 'public.calls_view'::regclass),
  (select md5(prosrc) from pg_proc where oid = 'public.zella_module_on(uuid,text)'::regprocedure),
  (select array_to_string(proconfig, ',') from pg_proc where oid = 'public.zella_business_deletion_freeze_note()'::regprocedure),
  (select string_agg(x, ',' order by x) from (
     select p.oid::regprocedure::text || has_function_privilege('anon', p.oid, 'execute') || has_function_privilege('authenticated', p.oid, 'execute')
            || has_function_privilege('service_role', p.oid, 'execute') || coalesce(p.proacl::text, 'default') x
       from pg_proc p where pronamespace = 'public'::regnamespace and proname like 'zella\_%') s1),
  (select string_agg(x, ',' order by x) from (select tablename || '.' || policyname || ':' || coalesce(qual, '') || ':' || coalesce(with_check, '') x from pg_policies where schemaname = 'public') s2),
  (select string_agg(x, ',' order by x) from (select indexrelid::regclass::text x from pg_index i join pg_class c on c.oid = i.indrelid where c.relnamespace = 'public'::regnamespace) s3),
  coalesce(to_regclass('public.zella_db_small_fixes_record')::text, 'no record table')));
