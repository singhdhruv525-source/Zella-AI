# The Siva page and the number calls are transferred to (25 Dec 2026, NN-6)

One file, with the owner's approval of its own (NN-4). No web app change goes with it, and no row changes.

1. Check (read): how many receptionists it is for, and how many stay refused until they get a number.

   ```sql
   select count(*) filter (where nullif(escalation_rules #>> '{transfer_to,phone}', '') is not null) as number_in_transfer_to_phone,
          count(*) filter (where nullif(escalation_rules #>> '{transfer_to,phone}', '') is null) as no_number_at_all
     from public.ai_agent_configs
    where escalation_rules ->> 'transfer_enabled' = 'true' and nullif(escalation_rules ->> 'transfer_number', '') is null;
   ```

   The first can publish nothing from the Siva page today. The second is refused before and after: transfers that are on need a number.
2. Apply `sql/zella_siva_transfer_number.sql` at read committed. `VERSION_MISMATCH` changes nothing.
3. Check (read): the three functions are this file's.

   ```sql
   select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p
    where p.oid in ('public.zella_validate_agent_config(uuid)'::regprocedure, 'public.zella_siva_page(uuid)'::regprocedure, 'public.zella_siva_draft_save(uuid,jsonb,text)'::regprocedure);
   ```

   Expected: `c40dd3b4b665b2795bf18b5dba1d4404`, `ace0c9b9a10b8261f87f74c6f587e758`, `9f9a12076aab53366e11722a16863265`.
4. Record it: the row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, the order file deleted, production's fingerprint captured again. In that pull request
   `tests/siva_transfer_number/run.sh` moves to `tests/lib/own_state.sh`, and the `ZLIVE_PENDING` line of `tests/e2e/run.sh` goes.

A page that is open while the file is applied keeps working: the state a save is made on does not change.

Rollback: `sql/rollback/zella_siva_transfer_number_rollback.sql` (exact, safe to run twice). After it the business of step 1 can again publish nothing from the Siva page.
