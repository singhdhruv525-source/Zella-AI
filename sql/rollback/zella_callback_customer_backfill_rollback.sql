-- Rollback of sql/zella_callback_customer_backfill.sql: exact. Turns contact_unverified back to false on exactly the
-- callbacks that file marked (its record table), then drops the record table, the (business, id) index on callbacks
-- it added (when no other constraint uses it), and its row in the failed payment stop's
-- payment_stop_tables (the list itself only when that file made it: empty, and #676 not applied). No other row or
-- column changes.
-- Refuses (BACKFILL_CONFLICT) if a recorded callback, turned back, would share its business, number and reason with
-- another live callback of an unknown caller whose number is verified (the index would refuse it); a person closes or
-- merges one first. A recorded callback that was since completed, cancelled or deleted is turned back too, or skipped
-- if gone. Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to run twice. Run it
-- before sql/rollback/zella_callback_customer_rollback.sql, with sql/rollback/run.sh and the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare v_conflict boolean;
begin
  if to_regclass('public.zella_callback_unverified_backfill') is null then return; end if;   -- nothing to turn back
  execute 'lock table public.callbacks in share row exclusive mode';
  execute $q$select exists (
      select 1 from public.zella_callback_unverified_backfill b
        join public.callbacks c on c.id = b.callback_id
        join public.callbacks o on o.id <> c.id and o.business_id = c.business_id and o.reason = c.reason
         and public.zella_digits(o.contact_number) = public.zella_digits(c.contact_number)
       -- a recorded callback this rollback turns back (still unverified and live), whether or not it has since been linked
       -- to a customer, against another live one it would then share a key with: the same customer, or both unlinked
       -- (CodeAnt P2 on #725)
       where c.contact_unverified and c.contact_number is not null and c.status not in ('completed', 'cancelled', 'needs_review')
         and o.customer_id is not distinct from c.customer_id and o.contact_number is not null and o.status not in ('completed', 'cancelled', 'needs_review')
         -- the other one is verified now, or will be once this rollback turns it back too
         and (not o.contact_unverified or exists (select 1 from public.zella_callback_unverified_backfill b2 where b2.callback_id = o.id)))$q$ into v_conflict;
  if v_conflict then
    raise exception 'BACKFILL_CONFLICT: a callback this rollback would turn back shares its number and reason with another live callback of an unknown caller; close or merge one first. Nothing was changed.';
  end if;
  execute 'update public.callbacks c set contact_unverified = false from public.zella_callback_unverified_backfill b where b.callback_id = c.id and c.contact_unverified';
  execute 'drop table public.zella_callback_unverified_backfill';
  -- the composite key's index on callbacks: only when that file made it (its comment) and nothing else uses it
  if to_regclass('public.callbacks_business_id_id_key') is not null
     and obj_description(to_regclass('public.callbacks_business_id_id_key'), 'pg_class') is not distinct from 'Zella Voice: (business, id) for composite foreign keys (TEN-5); added by sql/zella_callback_customer_backfill.sql'
     and not exists (select 1 from pg_constraint c where c.conindid = to_regclass('public.callbacks_business_id_id_key')) then
    execute 'drop index public.callbacks_business_id_id_key';
  end if;
  -- the failed payment stop's list: this table's row goes with the table, and the list itself only when it was made
  -- here: empty and #676's guard not there (#676 keeps it otherwise; the pattern of #705)
  if to_regclass('public.payment_stop_tables') is not null then
    execute 'delete from public.payment_stop_tables where table_name = ''zella_callback_unverified_backfill''';
    execute 'select not exists (select 1 from public.payment_stop_tables)' into v_conflict;
    if to_regprocedure('public.zella_payment_stop_guard()') is null and v_conflict then
      execute 'drop table public.payment_stop_tables';
    end if;
  end if;
end $$;
commit;
