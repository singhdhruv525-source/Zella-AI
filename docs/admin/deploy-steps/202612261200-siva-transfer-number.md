# The Siva page and the number calls are transferred to (25 Dec 2026, NN-6)

One file, with the owner's approval of its own (NN-4). No row changes. The web app's part (Settings' line "Passing calls to a person" and the page's own words) can go before or
after it: neither needs the other.

1. Check (read): how many receptionists it is for, and how many stay refused until they get a number.

   ```sql
   select count(*) filter (where nullif(escalation_rules #>> '{transfer_to,phone}', '') is not null) as number_in_transfer_to_phone,
          count(*) filter (where nullif(escalation_rules #>> '{transfer_to,phone}', '') is null
                             and escalation_rules ->> 'transfer_route' = 'fallback' and nullif(escalation_rules ->> 'fallback_number', '') is not null) as sent_to_the_fallback_number,
          count(*) filter (where nullif(escalation_rules #>> '{transfer_to,phone}', '') is null
                             and not (coalesce(escalation_rules ->> 'transfer_route', '') = 'fallback' and nullif(escalation_rules ->> 'fallback_number', '') is not null)) as no_number_at_all
     from public.ai_agent_configs
    where escalation_rules ->> 'transfer_enabled' = 'true' and nullif(escalation_rules ->> 'transfer_number', '') is null;
   ```

   The first two can publish nothing from the Siva page today. The third is refused before and after: transfers that are on need a number.
2. Apply `sql/zella_siva_transfer_number.sql` at read committed. `VERSION_MISMATCH` changes nothing.
3. Check (read): the three functions are this file's.

   ```sql
   select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)) from pg_proc p
    where p.oid in ('public.zella_validate_agent_config(uuid)'::regprocedure, 'public.zella_siva_page(uuid)'::regprocedure, 'public.zella_siva_draft_save(uuid,jsonb,text)'::regprocedure);
   ```

   Expected: `796e8bf628613db9a7ab3e6679eed969`, `ace0c9b9a10b8261f87f74c6f587e758`, `9f9a12076aab53366e11722a16863265`.
4. Record it: the row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, the order file deleted, production's fingerprint captured again. In that pull request
   `tests/siva_transfer_number/run.sh` moves to `tests/lib/own_state.sh`, and the `ZLIVE_PENDING` line of `tests/e2e/run.sh` goes.

A page that is open while the file is applied keeps working: the state a save is made on does not change.

Rollback: `sql/rollback/zella_siva_transfer_number_rollback.sql` (exact, safe to run twice). After it the businesses of step 1 can again publish nothing from the Siva page.
