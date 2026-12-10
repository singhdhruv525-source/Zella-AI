## Record suggestion stays in its business (tenant isolation finding F-03, Sev1; owner, 5 Dec 2026, D-169)

`sql/zella_record_suggestion_tenant.sql` is built, not applied. It changes `zella_appointment_record_trg`, its trigger,
and `zella_appointments_needing_record` (`TEN-3`, `TEN-5`); no rows change. It does not depend on any other pending
file. Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. Read only, before applying: both must answer as shown, otherwise stop and show the owner.

   ```sql
   select md5(pg_get_functiondef('public.zella_appointment_record_trg()'::regprocedure)),
          md5(pg_get_functiondef('public.zella_appointments_needing_record(uuid,integer)'::regprocedure));
   -- a460bac212eae3a416891bea9425171a, 9d4945b4fc2e810fbf648e8f9f1e2224
   select count(*) from public.appointments a join public.crm_records x on x.id = a.record_suggested_id
    where x.business_id <> a.business_id;
   -- 0 (any other number: list those bookings for the owner; the file stops with SUGGESTION_MISMATCH and changes nothing)
   select tgenabled, pg_get_triggerdef(oid) from pg_trigger where tgname = 'zella_appointment_record';
   -- O, CREATE TRIGGER zella_appointment_record BEFORE INSERT OR UPDATE OF record_id, customer_id ON public.appointments ...
   -- (anything else: stop and show the owner; the file stops with VERSION_MISMATCH and changes nothing)
   ```
2. Back up both function definitions (`pg_get_functiondef`) and the trigger definition (`pg_get_triggerdef`).
3. Apply `sql/zella_record_suggestion_tenant.sql` (read committed; it takes the schema change lock, then locks `appointments` against writes until it commits, so no booking change lands between its check and the new trigger; reads go on. If bookings stay busy for 10 seconds it stops with `LOCK_BUSY` and changes nothing: run it again. The trigger change then needs a moment with no reader on `appointments`; it waits at most 10 seconds more for one, else `LOCK_BUSY` and nothing changes. The rollback does the same). Verify: the two
   md5 values are `8c0e127268fba489c45c58d337893f17` and `0b630e56097e73191fceffdd1cf86cf4`.
4. Rollback if needed: `sql/rollback/zella_record_suggestion_tenant_rollback.sql` (refuses drift; restores both functions
   and the trigger exactly).

Tests: `tests/record_suggestion_tenant/run.sh`, `tests/tenant_isolation/suite.sh`.
