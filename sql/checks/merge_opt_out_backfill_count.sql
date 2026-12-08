-- Zella Voice: READ ONLY sizing check for sql/zella_merge_opt_out_backfill.sql (owner decision D-261). One SELECT, no
-- writes, no new objects: run it in a read-only transaction (`begin read only;` ... `rollback;`), only when the owner
-- has approved running it (an agent never runs it on production on its own). It needs none of #728's files: it reads
-- production as it is now (audit_logs, customers, contact_consents, and production's zella_digits).
-- It answers: how many earlier merges the backfill would look at, how many moved opt-ins dated after their merge it
-- would mark, and how many opt-outs it would carry (one per kept customer, channel and purpose), and in how many
-- businesses. It reads merges exactly as sql/zella_merge_keeps_opt_out.sql fills the merge ledger (customer.merged
-- audit records whose dropped record is still archived and names that kept record), and each carry with the backfill's
-- rule. Tested to give the same numbers as the backfill does on isolated copies (tests/merge_opt_out_backfill/run.sh);
-- one case can differ (two earlier merges into the same customer, the second on a channel the first already carried),
-- where this check may count one carry more than the backfill makes. It prints counts only: no name, number, address
-- or id (PRV-7).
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
), cc as (
  select c.*, case when jsonb_typeof(c.evidence) = 'object' and jsonb_typeof(c.evidence -> 'merged_from') = 'string'
                        and (c.evidence ->> 'merged_from') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                   then (c.evidence ->> 'merged_from')::uuid end as moved_from
    from public.contact_consents c
), merges as (   -- the merges production made: a row it moved has no merge time of #728's merge
  select l.* from ledger l
   where exists (select 1 from cc where cc.business_id = l.business_id and cc.moved_from = l.dropped_id and not (cc.evidence ? 'merge_of'))
), chain as (   -- the customer at the end of each kept record's chain, in the same business
  with recursive w(business_id, kept_id, cur, depth) as (
    select m.business_id, m.kept_id, m.kept_id, 0 from merges m
    union all
    select w.business_id, w.kept_id, l.kept_id, w.depth + 1 from w join ledger l on l.business_id = w.business_id and l.dropped_id = w.cur where w.depth < 100)
  select distinct on (business_id, kept_id) business_id, kept_id, cur as target from w order by business_id, kept_id, depth desc
), marks as (
  select cc.id from cc join merges m on cc.business_id = m.business_id and cc.moved_from = m.dropped_id
   where not (cc.evidence ?| array['merged_at', 'merge_of', 'backfill_mark']) and cc.status = 'opted_in' and cc.recorded_at > m.merged_at
), pairs as (
  select distinct m.business_id, m.dropped_id, m.kept_id, m.merged_at, ch.target, cc.channel, cc.purpose,
         public.zella_digits(t.phone) as tp, lower(t.email) as tm
    from merges m
    join chain ch on ch.business_id = m.business_id and ch.kept_id = m.kept_id
    join public.customers t on t.id = ch.target and t.business_id = m.business_id
    join cc on cc.business_id = m.business_id and cc.moved_from = m.dropped_id
), judged as (
  select p.*,
    (select c.status from cc c where c.business_id = p.business_id and c.channel = p.channel and c.purpose = p.purpose
        and c.moved_from = p.dropped_id and c.recorded_at <= p.merged_at
      order by c.recorded_at desc, (c.status = 'opted_out') desc limit 1) as d_state,
    (select c.status from cc c where c.business_id = p.business_id and c.channel = p.channel and c.purpose = p.purpose and c.recorded_at <= p.merged_at
        and (c.customer_id = p.target or (p.tp is not null and c.phone_digits = p.tp) or (p.tm is not null and c.email_lower = p.tm))
        and c.moved_from is distinct from p.dropped_id
      order by c.recorded_at desc, (c.status = 'opted_out') desc limit 1) as k_state,
    exists (select 1 from cc c where c.business_id = p.business_id and c.channel = p.channel and c.purpose = p.purpose and c.recorded_at > p.merged_at
        and (c.customer_id = p.target or (p.tp is not null and c.phone_digits = p.tp) or (p.tm is not null and c.email_lower = p.tm))
        and c.moved_from is distinct from p.dropped_id) as later,
    -- the customer's current state under the one consent rule, the marks above included: an opt-out always counts, an
    -- opt-in only once its time has come and when it is not a moved opt-in dated after its merge; an opt-out wins a tie
    (select c.status from cc c where c.business_id = p.business_id and c.channel = p.channel and c.purpose = p.purpose
        and (c.customer_id = p.target or (p.tp is not null and c.phone_digits = p.tp) or (p.tm is not null and c.email_lower = p.tm))
        and (c.status = 'opted_out' or (c.recorded_at <= clock_timestamp() and c.id not in (select id from marks)))
      order by c.recorded_at desc, (c.status = 'opted_out') desc limit 1) as now_state
  from pairs p
)
select (select count(*) from merges) as earlier_merges,
       (select count(*) from marks) as opt_ins_to_mark,
       (select count(*) from judged where (d_state = 'opted_out' or k_state = 'opted_out') and not later and now_state is distinct from 'opted_out') as opt_outs_to_carry,
       (select count(distinct business_id) from judged where (d_state = 'opted_out' or k_state = 'opted_out') and not later and now_state is distinct from 'opted_out') as businesses;
