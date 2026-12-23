## Dispatch destination (tenant isolation finding F-05; owner, 5 Dec 2026)

**Done, 8 Dec 2026 (owner's approval, card 08; migration log 20261208191217).** `sql/zella_dispatch_destination.sql` is applied: 0b8f40ab, 7cbefabb, 4f212ddb; both triggers enabled. Checked read only afterwards; every value is in `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`. **Grants differ:** production gives the three functions `{postgres=X,service_role=X}` (its default privileges grant EXECUTE to `service_role` on new public functions; the isolated copy has no such default, so the card expected postgres only). No tenant exposure. Follow-up: `sql/zella_service_role_default_grants.sql` (#744, not merged or applied; its own approval). **What an operator does now: nothing.** The steps below are kept as the record of the apply, not as instructions: their pre-checks describe production before it. A rollback needs the owner's approval.

`sql/zella_dispatch_destination.sql` was built, not applied, when the steps below were written; it is applied now (above). An outgoing text or email goes only to the verified
customer it names, of the same business, or with no customer to an active member of that business (`TEN-13`,
REQ-AUT-ISO-02). It is a table guard on `sms_messages` and `email_messages` and changes no function, so it has no
place in the messaging safety order: it applies before or after `sql/zella_texting_sender.sql`,
`sql/zella_texting_range_guard.sql` and `sql/zella_business_email_send.sql`, whose version checks it does not touch.
Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. Read only, before applying: count the outgoing rows that would not pass today, with a customer (not that customer's
   own number or address in the same business) and without one (not an active member's). The answer is
   `texts|emails`. An email counts unless it is exactly one valid address (`zella_valid_email`). The migration never checks or changes these rows (`DB-5`); it reports the same two numbers as a
   NOTICE (`tests/dispatch_destination/run.sh` checks they agree). A number above 0 is shown to the owner with the rows
   (they show which worker sent where; nothing is rewritten). After step 2 none of them can be made sendable again:
   setting one back to queued is refused (`DESTINATION_MISMATCH`), while receipts on them still record. The query uses the same +E.164 rule as the guard,
   written out because the function doesn't exist yet:

   <!-- dispatch-destination-check -->
   ```sql
   with n as (
     select m.business_id, m.customer_id, d.v as dest
       from public.sms_messages m,
            lateral (select regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g') as g) x,
            lateral (select case when coalesce(m.to_number, '') like '+%' and length(x.g) between 8 and 15 then '+' || x.g
                                 when length(x.g) = 10 then '+1' || x.g
                                 when length(x.g) = 11 and left(x.g, 1) = '1' then '+' || x.g end as v) d
      where m.direction = 'outbound'),
   p as (
     select c.business_id, c.id as customer_id, null::uuid as user_id, c.phone as raw from public.customers c
     union all
     select bm.business_id, null, bm.user_id, pr.phone from public.business_members bm join public.profiles pr on pr.id = bm.user_id
      where bm.status = 'active'),
   pn as (
     select p.business_id, p.customer_id, p.user_id, d.v as dest
       from p, lateral (select regexp_replace(coalesce(p.raw, ''), '\D', '', 'g') as g) x,
            lateral (select case when coalesce(p.raw, '') like '+%' and length(x.g) between 8 and 15 then '+' || x.g
                                 when length(x.g) = 10 then '+1' || x.g
                                 when length(x.g) = 11 and left(x.g, 1) = '1' then '+' || x.g end as v) d)
   select (select count(*) from n where n.dest is null or not exists (
             select 1 from pn where pn.business_id = n.business_id and pn.dest = n.dest
                and (pn.customer_id = n.customer_id or (n.customer_id is null and pn.user_id is not null))))
          || '|' ||
          (select count(*) from public.email_messages m
            where m.direction = 'outbound' and (not public.zella_valid_email(m.to_email) or not exists (
              select 1 from public.customers c where m.customer_id is not null and c.id = m.customer_id
                 and c.business_id = m.business_id and lower(trim(c.email)) = lower(trim(m.to_email))
              union all
              select 1 from public.business_members bm join auth.users u on u.id = bm.user_id
               where m.customer_id is null and bm.business_id = m.business_id and bm.status = 'active'
                 and lower(trim(u.email)) = lower(trim(m.to_email)))));
   ```

   Also read only: list the outgoing rows already `queued` (the one status a worker sends) whose destination would
   not pass. Step 2 refuses to apply (`QUEUED_MISMATCH` with the count, nothing changed) while any exists; the owner
   decides about each one (the migration never rewrites them, `DB-5`). Every column is a rule of the guard, written
   out as above:

   <!-- dispatch-destination-queued -->
   ```sql
   with e as (
     select m.id, m.business_id, m.customer_id, m.to_number, m.created_at,
            case when coalesce(m.to_number, '') like '+%' and length(regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g')) between 8 and 15
                    then '+' || regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g')) = 10 then '+1' || regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g')) = 11 and left(regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g'), 1) = '1'
                    then '+' || regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g') end as dest
       from public.sms_messages m where m.direction = 'outbound' and m.status = 'queued')
   select 'sms' as channel, e.id, e.business_id, e.customer_id, right(coalesce(e.to_number, ''), 4) as to_last4, e.created_at
     from e
    where e.dest is null or not exists (
      select 1 from public.customers c
       where e.customer_id is not null and c.id = e.customer_id and c.business_id = e.business_id
         and case when coalesce(c.phone, '') like '+%' and length(regexp_replace(coalesce(c.phone, ''), '\D', '', 'g')) between 8 and 15
                    then '+' || regexp_replace(coalesce(c.phone, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(c.phone, ''), '\D', '', 'g')) = 10 then '+1' || regexp_replace(coalesce(c.phone, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(c.phone, ''), '\D', '', 'g')) = 11 and left(regexp_replace(coalesce(c.phone, ''), '\D', '', 'g'), 1) = '1'
                    then '+' || regexp_replace(coalesce(c.phone, ''), '\D', '', 'g') end = e.dest
      union all
      select 1 from public.business_members bm join public.profiles pr on pr.id = bm.user_id
       where e.customer_id is null and bm.business_id = e.business_id and bm.status = 'active'
         and case when coalesce(pr.phone, '') like '+%' and length(regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g')) between 8 and 15
                    then '+' || regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g')) = 10 then '+1' || regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g')) = 11 and left(regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g'), 1) = '1'
                    then '+' || regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g') end = e.dest)
   union all
   select 'email', m.id, m.business_id, m.customer_id, null, m.created_at
     from public.email_messages m
    where m.direction = 'outbound' and m.status = 'queued' and (not public.zella_valid_email(m.to_email) or not exists (
      select 1 from public.customers c where m.customer_id is not null and c.id = m.customer_id
         and c.business_id = m.business_id and lower(trim(c.email)) = lower(trim(m.to_email))
      union all
      select 1 from public.business_members bm join auth.users u on u.id = bm.user_id
       where m.customer_id is null and bm.business_id = m.business_id and bm.status = 'active'
         and lower(trim(u.email)) = lower(trim(m.to_email))))
    order by 1, 6;
   ```
   (The same rules as the guard, written out because its functions don't exist yet; the number of rows equals the
   count `QUEUED_MISMATCH` reports.)

   After step 2 the same count is `select count(*) from public.sms_messages m where m.direction = 'outbound' and not
   public.zella_dispatch_destination_ok(m.business_id, m.customer_id, 'sms', m.to_number);` (and the same for
   `email_messages` and `to_email`).
2. Apply `sql/zella_dispatch_destination.sql` (read committed; it takes the schema change lock), outside busy
   texting hours. It counts the history (the NOTICE) before taking any table lock, so that scan blocks no writes. Then
   it locks both message tables against writes (reads go on) while it checks the outgoing queued rows and creates the
   triggers; writes wait for that part only. Each lock is waited for at most 10 s, else it stops with `LOCK_BUSY` and
   changes nothing: run it again. `QUEUED_MISMATCH`: see step 1. Verify: the three md5 values in the file's VERIFY line, and
   `select tgrelid::regclass from pg_trigger where tgname = 'zella_dispatch_destination';` returns both tables.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_dispatch_destination_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file; refuses if a
   function it made changed since; drops the two triggers and three functions; changes no rows).

Tests: `tests/dispatch_destination/run.sh`, `tests/tenant_isolation/suite/dispatch_destination_test.sql`
(`tests/tenant_isolation/suite.sh`), `tests/security/dispatch_destination_test.sql` (in `tests/security/run.sh`).
