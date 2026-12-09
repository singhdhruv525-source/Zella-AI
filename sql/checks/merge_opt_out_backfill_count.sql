-- Zella Voice: READ ONLY sizing check for sql/zella_merge_opt_out_backfill.sql (owner decision D-261). One SELECT, no
-- writes, no new objects: run it in a read-only transaction (`begin read only;` ... `rollback;`), only when the owner
-- has approved running it (an agent never runs it on production on its own). It needs none of #728's files: it reads
-- production as it is now (audit_logs, customers, contact_consents, and production's zella_digits).
-- It answers: how many earlier merges the backfill would look at, how many moved opt-ins dated after their merge it
-- would mark, and how many opt-outs it would carry (one per kept customer, channel and purpose), and in how many
-- businesses. It reads merges exactly as sql/zella_merge_keeps_opt_out.sql fills the merge ledger (customer.merged
-- audit records whose dropped record is still archived and names that kept record), and each carry with the backfill's
-- rule. Tested to give the same numbers as the backfill does on isolated copies (tests/merge_opt_out_backfill/run.sh),
-- a customer that absorbed more than one record included: the merges into one customer are judged in merge time
-- order, each seeing the opt-outs the earlier ones would carry (the backend review of bba58d3e). It prints counts
-- only: no name, number, address or id (PRV-7).
with au as (
  select a.business_id, a.entity_id as kept_id, a.created_at,
         case when jsonb_typeof(a.new_data -> 'merged_from') = 'string'
                   and (a.new_data ->> 'merged_from') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then (a.new_data ->> 'merged_from')::uuid end as dropped_id
    from public.audit_logs a
   where a.action = 'customer.merged' and a.entity_type = 'customer' and a.created_at is not null
), ledger as (
  select distinct on (au.business_id, d.id) au.business_id, d.id as dropped_id, k.id as kept_id, au.created_at as merged_at
    from au
    join public.customers k on k.id = au.kept_id and k.business_id = au.business_id
    join public.customers d on d.id = au.dropped_id and d.business_id = au.business_id
   where d.id <> k.id and d.status = 'archived'
     and case when jsonb_typeof(d.metadata -> 'merged_into') = 'string'
                   and (d.metadata ->> 'merged_into') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then (d.metadata ->> 'merged_into')::uuid end = k.id
   order by au.business_id, d.id, au.created_at desc
), mv as materialized (   -- the rows a merge moved (merged_from names a record), read once
  select c.id, c.business_id, c.channel, c.purpose, c.status, c.recorded_at, c.evidence, x.moved_from
    from public.contact_consents c
   cross join lateral (select case when jsonb_typeof(c.evidence) = 'object' and jsonb_typeof(c.evidence -> 'merged_from') = 'string'
                   and (c.evidence ->> 'merged_from') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then (c.evidence ->> 'merged_from')::uuid end as moved_from) x
   where jsonb_typeof(c.evidence) = 'object' and c.evidence ? 'merged_from' and x.moved_from is not null
), unmarked as (   -- the records production's merges moved rows from (no merge time of #728's merge)
  select distinct mv.business_id, mv.moved_from from mv where not (mv.evidence ? 'merge_of')
), merges as materialized (   -- the merges production made: a row it moved has no merge time of #728's merge
  select l.* from ledger l join unmarked u on u.business_id = l.business_id and u.moved_from = l.dropped_id
), hops as (   -- each ledger link as one lookup (business|dropped -> kept), so a chain step is one lookup, not a scan
  select coalesce(jsonb_object_agg(l.business_id::text || '|' || l.dropped_id::text, l.kept_id), '{}'::jsonb) as map from ledger l
), chain as (   -- the customer at the end of each kept record's chain, in the same business
  with recursive w(business_id, kept_id, cur, depth) as (
    select m.business_id, m.kept_id, m.kept_id, 0 from merges m
    union all
    select w.business_id, w.kept_id, (h.map ->> (w.business_id::text || '|' || w.cur::text))::uuid, w.depth + 1
      from w cross join hops h
     where w.depth < 100 and h.map ? (w.business_id::text || '|' || w.cur::text))
  select distinct on (business_id, kept_id) business_id, kept_id, cur as target from w order by business_id, kept_id, depth desc
), marks as materialized (
  select mv.id from mv join merges m on mv.business_id = m.business_id and mv.moved_from = m.dropped_id
   where not (mv.evidence ?| array['merged_at', 'merge_of', 'backfill_mark']) and mv.status = 'opted_in' and mv.recorded_at > m.merged_at
), pairs as (   -- each merge's channels and purposes, with the dropped record's latest state at the merge (its moved
  -- rows; an opt-out wins a tie)
  select m.business_id, m.dropped_id, m.kept_id, m.merged_at, ch.target, mv.channel, mv.purpose,
         public.zella_digits(t.phone) as tp, lower(t.email) as tm,
         (array_agg(mv.status order by mv.recorded_at desc, (mv.status = 'opted_out') desc) filter (where mv.recorded_at <= m.merged_at))[1] as d_state
    from merges m
    join chain ch on ch.business_id = m.business_id and ch.kept_id = m.kept_id
    join public.customers t on t.id = ch.target and t.business_id = m.business_id
    join mv on mv.business_id = m.business_id and mv.moved_from = m.dropped_id
   group by m.business_id, m.dropped_id, m.kept_id, m.merged_at, ch.target, mv.channel, mv.purpose, t.phone, t.email
), judged0 as (
  -- each read of the kept customer goes through contact_consents' own indexes (business, customer, number or address,
  -- channel), so the check grows with the rows, not their square
  select p.*,
    -- the kept record's state at the merge, and its time (an opt-out carried at an earlier merge into the same customer
    -- is added below, in merge time order)
    k.status as k_state, k.recorded_at as k_at,
    -- a later choice: not a row another merge moved (judged at its own merge; the backend review of bba58d3e)
    (l.one is not null) as later,
    -- the customer's current state under the one consent rule, the marks above included: an opt-out always counts, an
    -- opt-in only once its time has come and when it is not a moved opt-in dated after its merge; an opt-out wins a tie
    n.status as now_state, n.recorded_at as now_at
  from pairs p
  left join lateral (select c.status, c.recorded_at from public.contact_consents c
       where c.business_id = p.business_id and c.channel = p.channel and c.purpose = p.purpose and c.recorded_at <= p.merged_at
         and (c.customer_id = p.target or (p.tp is not null and c.phone_digits = p.tp) or (p.tm is not null and c.email_lower = p.tm))
         and (case when jsonb_typeof(c.evidence) = 'object' and jsonb_typeof(c.evidence -> 'merged_from') = 'string'
                   and (c.evidence ->> 'merged_from') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then (c.evidence ->> 'merged_from')::uuid end) is distinct from p.dropped_id
       order by c.recorded_at desc, (c.status = 'opted_out') desc limit 1) k on true
  left join lateral (select 1 as one from public.contact_consents c
       where c.business_id = p.business_id and c.channel = p.channel and c.purpose = p.purpose and c.recorded_at > p.merged_at
         and (c.customer_id = p.target or (p.tp is not null and c.phone_digits = p.tp) or (p.tm is not null and c.email_lower = p.tm))
         and not (jsonb_typeof(c.evidence) = 'object' and c.evidence ? 'merged_from')
         and coalesce(c.evidence ->> 'backfill', '') <> 'zella_merge_opt_out_backfill'
       limit 1) l on true
  left join lateral (select c.status, c.recorded_at from public.contact_consents c
       where c.business_id = p.business_id and c.channel = p.channel and c.purpose = p.purpose
         and (c.customer_id = p.target or (p.tp is not null and c.phone_digits = p.tp) or (p.tm is not null and c.email_lower = p.tm))
         and (c.status = 'opted_out' or (c.recorded_at <= clock_timestamp() and c.id not in (select id from marks)))
       order by c.recorded_at desc, (c.status = 'opted_out') desc limit 1) n on true
), seq as (   -- the merges into one customer, channel and purpose, in the backfill's order
  select j.*, row_number() over (partition by j.business_id, j.target, j.channel, j.purpose order by j.merged_at, j.dropped_id) as rn
    from judged0 j
), judged (business_id, target, channel, purpose, rn, merged_at, carry, last_carry) as (
  -- each merge sees the opt-outs carried at the earlier ones (dated at their merge; an opt-out wins a tie) in its kept
  -- state and in the customer's state now, as the backfill does when it runs them in order
  with recursive r (business_id, target, channel, purpose, rn, merged_at, carry, last_carry) as (
    select s.business_id, s.target, s.channel, s.purpose, s.rn, s.merged_at, x.carry, case when x.carry then s.merged_at end
      from seq s cross join lateral (select (s.d_state = 'opted_out' or s.k_state = 'opted_out') and not s.later
                                            and s.now_state is distinct from 'opted_out' as carry) x
     where s.rn = 1
    union all
    select s.business_id, s.target, s.channel, s.purpose, s.rn, s.merged_at, x.carry, case when x.carry then s.merged_at else r.last_carry end
      from r join seq s on s.business_id = r.business_id and s.target = r.target and s.channel = r.channel and s.purpose = r.purpose and s.rn = r.rn + 1
      cross join lateral (select (s.d_state = 'opted_out'
                                  or (case when r.last_carry is not null and (s.k_at is null or r.last_carry >= s.k_at) then 'opted_out' else s.k_state end) = 'opted_out')
                                 and not s.later
                                 and (case when r.last_carry is not null and (s.now_at is null or r.last_carry >= s.now_at) then 'opted_out' else s.now_state end)
                                     is distinct from 'opted_out' as carry) x
  )
  select * from r
)
select (select count(*) from merges) as earlier_merges,
       (select count(*) from marks) as opt_ins_to_mark,
       (select count(*) from judged where carry) as opt_outs_to_carry,
       (select count(distinct business_id) from judged where carry) as businesses;
