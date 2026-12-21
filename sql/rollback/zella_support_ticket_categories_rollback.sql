-- Undoes sql/zella_support_ticket_categories.sql exactly: the check support_tickets_category_check is dropped, so any
-- category text is accepted again (the tickets themselves are untouched). It refuses (ROLLBACK_DRIFT, nothing undone)
-- when a check of that name has another definition. Nothing to do when the check is absent. Safe to run twice.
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
  d text;
begin
  select pg_get_constraintdef(c.oid) into d from pg_constraint c
   where c.conrelid = 'public.support_tickets'::regclass and c.conname = 'support_tickets_category_check';
  if d is null then return; end if;
  if d <> want then
    raise exception 'ROLLBACK_DRIFT: support_tickets_category_check changed after zella_support_ticket_categories (%); nothing was undone', d;
  end if;
  alter table public.support_tickets drop constraint support_tickets_category_check;
end $$;
commit;
