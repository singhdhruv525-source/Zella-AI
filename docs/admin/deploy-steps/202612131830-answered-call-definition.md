## One shared definition of an answered call (D-286, 13 Dec 2026)

Two database files, then two redeploys, each with its own approval (`NN-4`, `DEC-1`), in this order. Between step 2
and step 5, reports carry no "caller spoke" fact, so new AI-handled calls count as not answered (only transfers count):
do steps 5 and 6 right after step 2.

1. Before (read only, the backup): save `pg_get_functiondef` of `zella_admin_industry_summary()`,
   `zella_reconcile_call(text,integer,jsonb)` and the ten functions part 2 edits (listed in its header), and
   `select pg_get_viewdef('public.calls_view'::regclass);`. Check `zella_admin_industry_summary()` is md5
   `771fb8fa8101544c0bf7605a1ceef6a0`, `zella_reconcile_call` `3ce8361c504180cd05c1def66c7914a1`, and calls_view's
   definition `c989772614930589957e2a0196ef9e22`. The files check each version themselves and refuse with
   `VERSION_MISMATCH` otherwise, changing nothing.
2. Apply `sql/zella_call_answered.sql` at read committed, as one transaction (`psql -X -v ON_ERROR_STOP=1 -f`, or the
   SQL editor with the whole file). Verify:
   - `select name, after_md5 from public.zella_call_answered_record;` lists the two edited functions;
   - `select md5(pg_get_functiondef('public.zella_call_answered(text,text,timestamptz,integer,text,boolean,text,boolean,integer)'::regprocedure));`
     equals the md5 in the file's guard;
   - `select public.zella_call_answered_min_seconds();` is 6, or the owner's setting;
   - from now on a greeting hang-up is `missed` and gets the usual missed-call callback (its checks at claim time), and a
     hidden number's missed call gets a staff note and no callback (before, that call's report failed with `NO_CONTACT`).
3. `sql/zella_business_clock.sql` comes before part 2 in the deploy order (it does not accept part 2's
   `zella_check_kpis` and `zella_performance_review`; part 2 accepts its versions).
4. Apply `sql/zella_call_answered_readers.sql` the same way. Verify:
   - `select kind, name from public.zella_call_answered_readers_record order by seq;` lists calls_view and the edited
     functions;
   - `select reloptions, relacl from pg_class where oid = 'public.calls_view'::regclass;` is unchanged from step 1;
   - `select count(*) from pg_proc where proname = 'zella_admin_calls';` is 1 (the new signature with `p_filter`;
     the earlier one is gone and its grants moved), and the admin's AI and phone Calls list still loads (it calls
     without `p_filter`);
   - a harmless read: the admin Overview and AI and phone load, and a row of
     `select public.zella_admin_calls(now() - interval '1 day', null, null, null, null, null, false, null, 1, 0);` (as a platform
     admin) carries `started_at` and `answered` beside its earlier fields. The web's switch to `started_at` for Recent
     calls and the Calls tab, and its filter tabs (All, Answered, Transferred, Missed, through `p_filter`), are another
     branch's, deployed after this step.
5. With its own approval, deploy the `voice-rules` edge function from this pull request. Its report now sends
   `p_caller_spoke`. Then make one test call that speaks and one that stays silent, and check
   `select caller_spoke from public.calls order by created_at desc limit 2;` shows true and false (never null for
   these two: if null, the provider sent no message list, so stop and report).
6. With its own approval, import the n8n workflow `n8n/workflows/zella-call-results.json` (generated from `n8n/src`;
   only its Plan code changed), keeping its credentials, webhook ID and published state (`AUT-7`).
7. For the record, read only: today's inbound calls under each rule, each business on its own day (its time zone,
   UTC when unset or unknown, as the Overview does; `DB-10`). Counts only, no personal data:

   ```sql
   select count(*) filter (where c.answered_at is not null or c.ai_handled) as old_rule,
          count(*) filter (where public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled, c.metadata ->> 'ended_reason', c.caller_spoke, (select public.zella_call_answered_min_seconds()))) as new_rule
     from public.businesses b
     cross join lateral (select case when exists (select 1 from pg_timezone_names z where z.name = b.timezone) then b.timezone else 'UTC' end as tz) z
     join public.calls c on c.business_id = b.id and c.direction = 'inbound' and c.created_at >= (date_trunc('day', now() at time zone z.tz) at time zone z.tz)
    where b.cancelled_at is null;
   ```
8. Record it: append `zella_call_answered` and then `zella_call_answered_readers` to `sql/MANIFEST`, refresh
   `sql/live/production.fingerprint` read only, move both `docs/schema-status.d/` rows into `docs/SCHEMA_STATUS.md` as
   applied, and remove both `docs/admin/deploy-order.d/` files.
9. Rollback, if needed, newest first:
   - redeploy the earlier `voice-rules` and Call Results. The old 12 argument writer stays, so that order is safe
     either way;
   - `sql/rollback/run.sh sql/rollback/zella_call_answered_readers_rollback.sql ...`;
   - `sql/rollback/run.sh sql/rollback/zella_call_answered_rollback.sql ...`.

   Each puts back exactly what was there and refuses (`ROLLBACK_DRIFT`, nothing changed) if anything changed since.
   `calls.caller_spoke` stays, with its values (`DB-4`); dropping it later is a separate change with the owner's
   approval.
