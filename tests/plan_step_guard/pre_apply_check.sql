-- Read only, before step 9a (sql/zella_plan_step_guard.sql; docs/admin/DEPLOY_ORDER.md): the waiting Custom price
-- requests that lack what 9a requires (the business's size: business_users, business_locations and
-- business_minutes_per_month, and "Why Custom": custom_reason). After 9a such a request can't be approved as it is,
-- so a person decides about each before 9a is applied (CodeRabbit on #227). One row per request: its id, its business
-- and what it lacks. No prices, no costs, no people. It only reads; nothing is changed.
select r.id, r.business_id,
       array_to_string(array_remove(array[
         case when r.plan_values ->> 'business_users' is null then 'business_users' end,
         case when r.plan_values ->> 'business_locations' is null then 'business_locations' end,
         case when r.plan_values ->> 'business_minutes_per_month' is null then 'business_minutes_per_month' end,
         case when length(btrim(coalesce(r.plan_values ->> 'custom_reason', ''))) < 5 then 'custom_reason' end], null), ',') as lacks
  from public.custom_plan_requests r
 where r.status = 'pending'
   and (r.plan_values ->> 'business_users' is null or r.plan_values ->> 'business_locations' is null
        or r.plan_values ->> 'business_minutes_per_month' is null
        or length(btrim(coalesce(r.plan_values ->> 'custom_reason', ''))) < 5)
 order by r.requested_at;
