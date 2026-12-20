-- Zella Voice: support ticket categories are a fixed list, checked in the database (owner, 20 Dec 2026: "Fixed list").
-- What it adds: the check support_tickets_category_check, category null or one of the stable keys
--   calls, texts_email, calendar, billing, setup, account, other
-- (shown as Calls, Texts and email, Calendar and bookings, Billing, Setup, Account and access, Other: web/src/supportLabels.js).
-- The edge function owner-provision-business refuses any other key first (ticket_create, ticket_update), with words.
-- An existing value outside the list: the file refuses (CATEGORY_NOT_IN_LIST, with the count) and changes nothing. Not a
-- NOT VALID check: Postgres checks every row an update writes even under NOT VALID, so a ticket with an old value could
-- not even be resolved until someone chose a new category. Production holds no tickets (read only, 20 Dec 2026), so the
-- check is added validated; the scan is of an empty table.
-- Version guard: a check of that name with another definition is refused (VERSION_MISMATCH); this file's own check is
-- left as it is (safe to run twice, DB-2). The column must be text. Afterwards the check must be present and validated.
-- Read committed only, under the zella_schema_change lock; gives up after a 2 second wait for the table (lock_timeout,
-- AI-12), changing nothing: run it again.
-- Needs the owner's approval before it is applied to production (NN-4). Rollback:
-- sql/rollback/zella_support_ticket_categories_rollback.sql. Verify: tests/support_ticket_categories/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$
declare
  want constant text := 'CHECK (((category IS NULL) OR (category = ANY (ARRAY[''calls''::text, ''texts_email''::text, ''calendar''::text, ''billing''::text, ''setup''::text, ''account''::text, ''other''::text]))))';
  d text; n bigint;
begin
  if (select format_type(a.atttypid, a.atttypmod) from pg_attribute a
       where a.attrelid = to_regclass('public.support_tickets') and a.attname = 'category' and not a.attisdropped) is distinct from 'text' then
    raise exception 'VERSION_MISMATCH: support_tickets.category is missing or not text; nothing was changed';
  end if;
  select pg_get_constraintdef(c.oid) into d from pg_constraint c
   where c.conrelid = 'public.support_tickets'::regclass and c.conname = 'support_tickets_category_check';
  if d is not null and d <> want then
    raise exception 'VERSION_MISMATCH: support_tickets_category_check is not this file''s check (%); nothing was changed', d;
  end if;
  if d is null then
    lock table public.support_tickets in share row exclusive mode;
    select count(*) into n from public.support_tickets
     where category is not null and category not in ('calls', 'texts_email', 'calendar', 'billing', 'setup', 'account', 'other');
    if n > 0 then
      raise exception 'CATEGORY_NOT_IN_LIST: % ticket(s) have a category outside the list; choose a listed one for each first. Nothing was changed', n;
    end if;
    alter table public.support_tickets add constraint support_tickets_category_check check (category is null or category in
      ('calls', 'texts_email', 'calendar', 'billing', 'setup', 'account', 'other'));
    comment on constraint support_tickets_category_check on public.support_tickets is 'zella_support_ticket_categories.sql: the fixed category list (owner, 20 Dec 2026)';
  end if;
  if not exists (select 1 from pg_constraint c where c.conrelid = 'public.support_tickets'::regclass
                  and c.conname = 'support_tickets_category_check' and c.convalidated and pg_get_constraintdef(c.oid) = want) then
    raise exception 'VERSION_MISMATCH: support_tickets_category_check is not this file''s validated check after applying';
  end if;
end $$;
commit;
