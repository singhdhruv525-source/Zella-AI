# Card 727-0c (OWNER-ONLY, optional, NN-4, TEN-5): prebuild sms_messages_business_id_id_key CONCURRENTLY

Read-only today (18:37 UTC): sms_messages has 1 row, 112 kB; the index and the constraint are absent; texting is not live.
What changes: one unique index on sms_messages (business_id, id). id is already the primary key, so no row can fail.
Recommendation: with 1 row this step is optional. If skipped, 727-1 builds the same index inside its own transaction
(rehearsed both ways). Do it only if the owner wants texts never blocked even for a moment.
Owner steps (SQL Editor; run each as its own statement, outside any transaction):
1. Read only:  select count(*) as rows, pg_size_pretty(pg_total_relation_size('public.sms_messages')) as size from public.sms_messages;
2. Build:      create unique index concurrently if not exists sms_messages_business_id_id_key on public.sms_messages (business_id, id);
3. Check:      select indisvalid from pg_index where indexrelid = 'public.sms_messages_business_id_id_key'::regclass;
   Expect true. If false: drop index concurrently public.sms_messages_business_id_id_key; then step 2 again.
Then I check read only that its text is exactly what 727-1 accepts:
   select pg_get_indexdef('public.sms_messages_business_id_id_key'::regclass)
     = 'CREATE UNIQUE INDEX sms_messages_business_id_id_key ON public.sms_messages USING btree (business_id, id)';  (true)
Rollback (only before 727-1 is applied): drop index concurrently if exists public.sms_messages_business_id_id_key;
After 727-1, its own rollback drops the key and its index.
