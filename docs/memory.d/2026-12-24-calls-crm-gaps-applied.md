# 24 Dec 2026: CRM Calls page, spam hold, industry CRM tab, four test-found gaps (owner approved, #993, #994, #997, #999)

The owner said "start deploying". Nine database files went into production, rehearsed on main `c1a842a7b`:
1. `zella_calls_search_page` (#993), migration log 20261224125755.
2. `zella_call_mark_spam` (#993), migration log 20261224130208.
3. `zella_industry_crm_dashboard` (#994), migration log 20261224134108. The first attempt timed out at Supabase's approval prompt and changed nothing; the owner asked for it to be sent again.
4. `zella_spam_hold` (#997), pasted by the owner with no migration log row.
5. `zella_calls_view_fast` (#997), migration log 20261224134701.
6. `zella_send_refused_opt_out` (#999), migration log 20261224134757.
7. `zella_tenant_late_links` (#999), migration log 20261224135032.
8. `zella_activation_fallback` (#999), migration log 20261224135107.
9. `zella_slot_seconds` (#999), migration log 20261224135241.

**Held back on purpose:**
- `zella_export_admin_reasons` (#999): once it is applied, `zella_google_profile_sign_in` refuses with `VERSION_MISMATCH` on `zella_export_left_out` (tested on the isolated copy). It goes after the Google file, as the deploy order puts it. Its order file's note "in any order" is not true for the Google file.
- `zella_payment_stop_call_attempts` (#999): held at the time for the CodeAnt note, then fixed by #1004. It is not applied yet.

**Rehearsed first:**
- `tests/release_rehearsal/run.sh --keep-going`: 178 checks passed, 0 failed. The first run refused because the test server had stopped.
- The nine alone on the isolated copy of production: each applied twice with the same result, and the rollbacks in reverse brought back production exactly.
- Every later pending file still applies after them, the Google pair then `zella_export_admin_reasons` included.
- owner-provision-business tests: 629 passed, 0 failed.

**Read only before:**
- Public functions 2337 `d8cb8f84`.
- `zella_workspace_navigation` at `bd91ba9c`.
- 3 CRM record types and 28 industries.
- 0 callbacks waiting.
- `calls_live`, `sms_live` and `email_live` off.

**After each file:** each equalled the isolated build, and the checks in the deploy steps held. In particular, the industry dashboards were exactly as the steps list them. At the end:
- Public functions 2349 `ab498736`.
- Fingerprint 256 groups and 8,731 items (`d3fd2f69`).
- `tests/lib/live_check.sh` passes.

**Edge function:** the owner deployed owner-provision-business v47 from `c1a842a7b` (the industry CRM actions). All 52 deployed files equal that commit, compared by md5 (read only). Main has since moved its `_shared/catalog.json` (#998 and #1001), which is not deployed.

No switch changed. The web parts wait for hosting.
