-- Zella Voice test helper (isolated test database only, QA-1): makes zella_erase_customer and
-- zella_receive_inbound_email what PR #728 (sql/zella_merge_keeps_opt_out.sql at bdcd11db) makes of them, with #728's own
-- exact text edits, copied from that file, and checks the result is a version #728 lists. #728 itself needs files that
-- are not on this branch (sql/zella_consent_tie_opt_out.sql), so tests/erase_customer_everything/run.sh uses this to
-- prove that sql/zella_erase_customer_everything.sql accepts #728's versions and that its rollback restores them.
-- Raises TEST_FAIL when an edit's text is not found exactly once or the result is not a version #728 lists.

do $zt$
declare d text := pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure);
begin
  if (length(d) - length(replace(d, $zo$  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;$zo$, ''))) / length($zo$  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;$zo$) <> 1 then raise exception 'TEST_FAIL #728 edit 1 of public.zella_erase_customer(uuid,uuid) not found once'; end if;
  d := replace(d, $zo$  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;$zo$, $zn$  -- zella_merge_keeps_opt_out: the customer-structure lock, shared, before the first write (the approval is used
  -- below, then the customer's messages, calls and tasks before the customer row), so an erase never meets a merge
  perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || p_business_id::text, 0));
  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;$zn$);
  if md5(d) not in ('200f4bc1b16c31dba0101a8eda00f6b0', 'c2be72511db3b9c95bf54ed740901001', '518480900aeb90306250cd9e569e0ce4', '0b9e9563bea1f0a1574d1d02d7e4e99b', 'a40055607891d7dce7a87492750c6b5a', '271472cb3465421de676935fdd28f4a3', 'bcdbfecaa2d47d0e899a3b8f6335cdfa', '7501e3d5861aa4c5647ea28cea529a53', '173b9f8328dd2509098020c691c4ba22', 'fb7de46c7ed73a07610c2e9e587aa6e5', '5ab2f1cfab1bd5cdb6390a4a38bf8866', '2b9208caea05cf2ea99f9141dc5975ff') then raise exception 'TEST_FAIL #728''s edits of public.zella_erase_customer(uuid,uuid) gave %, not a version #728 lists', md5(d); end if;
  execute d;
end $zt$;

do $zt$
declare d text := pg_get_functiondef('public.zella_receive_inbound_email(text,jsonb)'::regprocedure);
begin
  if (length(d) - length(replace(d, $zo$  if v_biz is null then return jsonb_build_object('result', 'no_business'); end if;$zo$, ''))) / length($zo$  if v_biz is null then return jsonb_build_object('result', 'no_business'); end if;$zo$) <> 1 then raise exception 'TEST_FAIL #728 edit 1 of public.zella_receive_inbound_email(text,jsonb) not found once'; end if;
  d := replace(d, $zo$  if v_biz is null then return jsonb_build_object('result', 'no_business'); end if;$zo$, $zn$  if v_biz is null then return jsonb_build_object('result', 'no_business'); end if;
  -- zella_merge_keeps_opt_out (CodeAnt P1 on #728; NN-8): it finds its customer by the sender's address and writes rows
  -- that reference it, so it takes the business's customer-structure lock in shared mode first, before any customer
  -- read or lock: a merge in progress finishes first
  perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || v_biz::text, 0));$zn$);
  if (length(d) - length(replace(d, $zo$      update public.customers set do_not_email = true, email_suppressed_at = now(), email_suppressed_reason = 'unsubscribed'$zo$, ''))) / length($zo$      update public.customers set do_not_email = true, email_suppressed_at = now(), email_suppressed_reason = 'unsubscribed'$zo$) <> 1 then raise exception 'TEST_FAIL #728 edit 2 of public.zella_receive_inbound_email(text,jsonb) not found once'; end if;
  d := replace(d, $zo$      update public.customers set do_not_email = true, email_suppressed_at = now(), email_suppressed_reason = 'unsubscribed'$zo$, $zn$      v_cust := public.zella_customer_lock_final(v_biz, v_cust);   -- zella_merge_keeps_opt_out: after any merge wait, the kept customer
      update public.customers set do_not_email = true, email_suppressed_at = now(), email_suppressed_reason = 'unsubscribed'$zn$);
  if md5(d) not in ('acfa29914d10ac61f4bda3bfb8cd5f21', 'dbadd571114e05e76bb6dcb08c351f0f') then raise exception 'TEST_FAIL #728''s edits of public.zella_receive_inbound_email(text,jsonb) gave %, not a version #728 lists', md5(d); end if;
  execute d;
end $zt$;
