-- Zella Voice test helper (isolated test database only, QA-1): makes today's zella_erase_customer (25fc9e8f, production
-- since 23 Dec 2026) what #728 (sql/zella_merge_keeps_opt_out.sql) makes of it, with that file's own exact edit: the
-- customer-structure lock before the first write. The real file goes with its whole branch: the release rehearsal of both
-- together applies it. Raises TEST_FAIL when the text isn't found once or the result isn't #728's version (33307a72).
do $zt$
declare d text := pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure);
  o constant text := $zo$  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;$zo$;
  n constant text := $zn$  -- zella_merge_keeps_opt_out: the customer-structure lock, shared, before the first write (the approval is used
  -- below, then the customer's messages, calls and tasks before the customer row), so an erase never meets a merge
  perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || p_business_id::text, 0));
  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;$zn$;
begin
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception 'TEST_FAIL #728''s text is not in zella_erase_customer exactly once'; end if;
  d := replace(d, o, n);
  if md5(d) <> '33307a72d828181ed858df33f67d4eda' then raise exception 'TEST_FAIL #728''s edit gave %, not its version', md5(d); end if;
  execute d;
end $zt$;
