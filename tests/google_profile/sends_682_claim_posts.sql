-- tests/google_profile/run.sh only (isolated copies): zella_review_claim_posts as sql/zella_payment_stop_sends.sql (#682,
-- pending, before this file in docs/admin/deploy-order.txt) leaves it: that file's two exact text changes on production's
-- version, copied from it (#682 at 71cd5547). The result must be that file's md5, cf902679... Its other prerequisites
-- don't apply on production's copy, so only this one function is changed here, as the mailbox version is.
do $x$
declare d text := pg_get_functiondef('public.zella_review_claim_posts(integer)'::regprocedure);
begin
  if md5(d) <> '80818e861c1ade88bfd03d448946d2bd' then raise exception 'not production''s zella_review_claim_posts'; end if;
  d := replace(d, $o$  with c as (
    update public.reviews r set status = 'posting'$o$, $n$  -- zella_payment_stop_sends (D-209 (d)): a stopped business's approved reply is skipped with the reason, its text kept
  -- (it stays skipped after payment; the owner approves it again). Fair batches (SCL-2): the 200 oldest approved replies
  -- the claim could post (an active source, as below), one stop check per business among them, only the stopped ones
  -- skipped; the others are claimed, so a stopped business's replies are always reached
  with cand as (select y.id, y.business_id from public.reviews y
                 where y.provider = 'google' and y.status = 'approved'
                   and exists (select 1 from public.review_sources s where s.business_id = y.business_id and s.status = 'active')
                 order by y.decided_at limit 200),
       stopped as (select d.business_id from (select distinct cand.business_id from cand) d
                    where coalesce((public.zella_payment_stop_note(d.business_id, 'automations') ->> 'enforced')::boolean, false))
  update public.reviews x set status = 'skipped', post_error = 'payment_stopped', updated_at = now()
    from cand where x.id = cand.id and cand.business_id in (select stopped.business_id from stopped);
  with c as (
    update public.reviews r set status = 'posting'$n$);
  d := replace(d, $o$where x.provider = 'google' and ((x.status = 'approved'$o$, $n$where x.provider = 'google' and not coalesce((public.zella_payment_stop(x.business_id) ->> 'enforced')::boolean, false) and ((x.status = 'approved'$n$);
  execute d;
end $x$;
