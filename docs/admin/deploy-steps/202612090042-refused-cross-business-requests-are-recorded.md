## Refused cross-business requests are recorded (tenant isolation finding F-13, group REC; 5 Dec 2026)

**Done, 8 Dec 2026 (owner's approval, card 07; migration log 20261208190956).** `sql/zella_tenant_mismatch_log.sql` is applied (after two confirmation prompt timeouts): table fingerprint b597dc27, 0 rows. On production nothing records into it yet: its only callers are the pending work envelope files (`zella_envelope_reminders`, `zella_envelope_followup_texts`), and no edge function or workflow posts to `zella_record_tenant_mismatch`; a refusal is still only an error until those land (CodeAnt on #745). Checked read only afterwards; every value is in `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`. **What an operator does now: nothing.** The steps below are kept as the record of the apply, not as instructions: their pre-checks describe production before it. A rollback needs the owner's approval.

`sql/zella_tenant_mismatch_log.sql` was built, not applied, when the steps below were written; it is applied now (above). It adds new objects only: the append only table
`tenant_mismatches` and the functions `zella_record_tenant_mismatch(jsonb)` (record plus one grouped urgent
`tenant_mismatch` alert), `zella_refuse_tenant_mismatch(jsonb)` (raises `TENANT_MISMATCH: <reason>`, errcode 23514)
`zella_tenant_mismatch_clean(jsonb)` and `zella_tenant_mismatches_fingerprint()` (the one table fingerprint the checks below use). It changes no existing function or table. It comes **before** any file
that calls these functions (the tenant isolation groups G1, G3 and G6 that adopt it). Each step needs the owner's
approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. Read only, before applying: the check below must answer `t|t|t|t` (the dependencies are there, and nothing of this
   file exists yet or it is this file's version; the file checks the same itself and stops with `VERSION_MISMATCH`).

   <!-- tenant-mismatch-log-check -->
   ```sql
   select to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is not null,
          to_regprocedure('public.zella_mfa_satisfied()') is not null,
          -- the table absent, or exactly this file's (its one fingerprint function; run only when it exists)
          case when to_regclass('public.tenant_mismatches') is null then true
               when to_regprocedure('public.zella_tenant_mismatches_fingerprint()') is null then false
               else (xpath('/row/f/text()', query_to_xml('select public.zella_tenant_mismatches_fingerprint() as f', false, true, '')))[1]::text
                    = 'b597dc272cfffb53384cf2cd4d34ae4b' end,
          -- each of the five functions absent, or this file's definition with this file's grants
          not exists (select 1 from (values
              ('public.zella_tenant_mismatch_clean(jsonb)', '4cc72ceeafd01a7478399f20ae7a7122', 'anon:false,authenticated:false,public:false,service_role:true'),
              ('public.zella_record_tenant_mismatch(jsonb)', '671cb4f5fd591199e643af3e71a9ff57', 'anon:false,authenticated:false,public:false,service_role:true'),
              ('public.zella_refuse_tenant_mismatch(jsonb)', '106987c74600ecb691f319af8b36d172', 'anon:false,authenticated:false,public:false,service_role:true'),
              ('public.zella_tenant_mismatches_append_only()', '752943699c4cccad80d6af8dbba03891', 'anon:false,authenticated:false,public:false,service_role:false'),
              ('public.zella_tenant_mismatches_fingerprint()', '974317ff96bac6cfbae331650f3bf821', 'anon:false,authenticated:false,public:false,service_role:false')) v(sig, want, grants)
            where to_regprocedure(sig) is not null and (md5(pg_get_functiondef(to_regprocedure(sig))) <> want
              or (select string_agg(r || ':' || has_function_privilege(r, to_regprocedure(sig), 'execute'), ',' order by r)
                    from unnest(array['anon', 'authenticated', 'public', 'service_role']) r) <> grants));
   ```
2. Apply `sql/zella_tenant_mismatch_log.sql` (read committed; it takes the schema change lock). Nothing else waits:
   the new table is empty and nothing calls the functions yet. Verify:
   `select to_regclass('public.tenant_mismatches'), to_regprocedure('public.zella_record_tenant_mismatch(jsonb)');`
   returns both names.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_tenant_mismatch_log_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file). It refuses
   while another function still calls the log (`IN_USE`: roll those back first), while the log holds records
   (`ROWS_PRESENT`: export them first; then the owner may discard them with `set zella.discard_tenant_mismatches = 'yes'`
   in the same session), and when anything it added changed since (`ROLLBACK_DRIFT`; for the table: columns, constraints, indexes, policies,
   grants, trigger and row security). It waits at most 5 seconds for the table and otherwise stops (`LOCK_BUSY`). Alerts
   already raised stay.

Tests: `tests/tenant_mismatch_log/run.sh`, `tests/security/tenant_mismatch_test.sql` (in `tests/security/run.sh`).
