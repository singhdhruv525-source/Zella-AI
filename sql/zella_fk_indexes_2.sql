-- Zella Voice: an index for the foreign keys added since sql/zella_db_small_fixes.sql (DB-15).
-- WHY: 24 foreign keys had no full index starting with their columns (production, read only, 22 Dec 2026: the same 24 as the isolated
--   copy). Without a usable one, deleting or changing the parent row reads the whole child table.
-- WHAT IT ADDS: 23 indexes.
--   * 21 of the 24 keys get one.
--   * 3 need none: a partial index already serves them. billing_plan_changes.restore_plan_id (billing_plan_changes_restore_idx),
--     support_chats.application_id (support_chats_application) and support_chats.business_id (support_chats_business) are each
--     limited only to "the key's own column is not null", and a lookup by that column never needs a row where it is empty.
--   * sql/zella_tenant_link_arrays.sql (built, not applied) adds 9 keys on (business_id, column) with no index. 7 of them are served by
--     indexes above, which hold both columns, so one index serves both of a table's keys; 2 need their own, and get it here:
--     billing_plan_changes (business_id, restore_plan_id) and call_costs (business_id, call_id).
--   An index on a column that may be empty leaves the empty rows out.
-- ORDER: before or after every other pending file. It names columns, never keys, and all of them exist today. An index that starts
--   with the same columns in the same order and is usable is kept and not made again.
-- PRODUCTION, read only, 22 Dec 2026: 12 of the 14 tables hold nothing and the 2 help tables 16 kB each, so plain CREATE INDEX: it
--   blocks writes to its table, never reads, for milliseconds, and waits at most 3 seconds for its lock (then nothing has changed).
-- VERSION GUARD (DB-3): a missing table or column, or one of these names on another index, stops it (VERSION_MISMATCH, nothing changed).
--   Read committed, zella_schema_change lock, safe to run twice (DB-2). No data, permission or function changes.
-- CHECK (expect no rows): tests/db_index_brand_fixes/unindexed.sql.
-- TESTS: tests/db_index_brand_fixes/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_fk_indexes_2_rollback.sql drops only the indexes carrying this file's mark.
-- DEPLOY: with the owner's approval (NN-4). Rules: DB-2, DB-3, DB-4, DB-15, SCL-1.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare
  r record; v_rel regclass; v_cols int2[]; v_idx regclass; v_def text;
  c_mark constant text := 'created by sql/zella_fk_indexes_2.sql';
begin
  for r in select t.tbl, string_to_array(t.cols, ',') as cols, t.filled, t.tbl || '_' || replace(t.cols, ',', '_') || '_fkx' as idx from (values
      -- table, columns, the column whose empty rows are left out
      ('ai_text_replies', 'inbound_sms_id,business_id', null),
      ('billing_checkout_plan_addons', 'business_id,checkout_id', null),
      ('billing_plan_changes', 'verification_id,business_id', 'verification_id'),
      ('billing_plan_changes', 'business_id,restore_plan_id', 'restore_plan_id'),
      ('business_assistants', 'desired_version_id,business_id', 'desired_version_id'),
      ('business_assistants', 'synced_version_id,business_id', 'synced_version_id'),
      ('call_costs', 'business_id,call_id', null),
      ('help_article_versions', 'changed_by', 'changed_by'),
      ('help_articles', 'published_by', 'published_by'),
      ('help_articles', 'updated_by', 'updated_by'),
      ('plan_change_verifications', 'change_id,business_id', 'change_id'),
      ('renewal_change_invoices', 'business_id,checkout_id', null),
      ('renewal_checkouts', 'business_plan_id,business_id', 'business_plan_id'),
      ('renewal_checkouts', 'subscription_id,business_id', null),
      ('renewal_checkouts', 'to_plan_id,business_id', 'to_plan_id'),
      ('signup_applications', 'decided_by', 'decided_by'),
      ('signup_applications', 'finish_link_sent_by', 'finish_link_sent_by'),
      ('signup_applications', 'hold_checkout_id', 'hold_checkout_id'),
      ('signup_applications', 'removed_by', 'removed_by'),
      ('signup_checkouts', 'business_id', null),
      ('support_chat_messages', 'author_id', 'author_id'),
      ('support_chat_messages', 'chat_id,business_id', null),
      ('support_chats', 'assigned_to', 'assigned_to')) t(tbl, cols, filled) order by 1, 2 loop
    v_rel := to_regclass('public.' || r.tbl);
    select array_agg(a.attnum order by x.ord) into v_cols from unnest(r.cols) with ordinality x(col, ord)
      join pg_attribute a on a.attrelid = v_rel and a.attname = x.col and not a.attisdropped;
    if v_rel is null or v_cols is null or cardinality(v_cols) <> cardinality(r.cols) then
      raise exception 'VERSION_MISMATCH: %(%) is missing', r.tbl, array_to_string(r.cols, ', ');
    end if;
    v_def := format('CREATE INDEX %s ON public.%s USING btree (%s)%s', r.idx, r.tbl, array_to_string(r.cols, ', '),
                    coalesce(' WHERE (' || r.filled || ' IS NOT NULL)', ''));
    v_idx := to_regclass('public.' || r.idx);
    if v_idx is not null and (not exists (select 1 from pg_index where indexrelid = v_idx and indisvalid) or pg_get_indexdef(v_idx) <> v_def) then
      raise exception 'VERSION_MISMATCH: % already exists and is not the index this file makes', r.idx;
    end if;
    -- a usable index that starts with these columns is kept: valid, and limited to nothing but "one of them is not null"
    continue when exists (select 1 from pg_index i where i.indrelid = v_rel and i.indisvalid and i.indisready and i.indislive
                            and (i.indkey::int2[])[0:cardinality(v_cols) - 1] = v_cols
                            and (i.indpred is null or pg_get_expr(i.indpred, i.indrelid) = '(' || r.filled || ' IS NOT NULL)'));
    execute v_def;
    execute format('comment on index public.%I is %L', r.idx, c_mark);   -- what the rollback looks for
  end loop;
end $do$;
commit;
