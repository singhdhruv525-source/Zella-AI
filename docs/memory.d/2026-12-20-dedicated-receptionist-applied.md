# 20 Dec 2026: the dedicated receptionist (D-276) applied and its three edge functions released, everything switched off (owner approved)

**Database, in deploy order** (each checked read only before and after against an isolated build of the same queue):
`zella_ai_eval_runner` (migration log 20261220173840), `zella_provider_deletions_assistant` (20261220174012) and
`zella_provider_deletions_assistant_validate` (20261220174031, both checks validated), `zella_knowledge_cap`
(20261220174738), then `zella_dedicated_receptionist`, `zella_assistant_sync_queue` and
`zella_dedicated_receptionist_calls` pasted by the owner (no log rows, each on the first paste), then
`zella_assistant_sync_worker` (20261220175409), `zella_dedicated_receptionist_outbound` (20261220175555) and
`zella_assistant_sync_wake` (20261220175848). The connection files went after a read-only check that the text sent hashed
exactly as the file from `begin;`. Production and that build then had the same text for all 1,963 public functions
(aggregate `32838cf7...`) and the same fingerprint (7,625 items, lines `c1fe921e...`).

**Everything stays off.** `dedicated_receptionist_live` false, the pilot scope empty, 0 `business_assistants` rows,
`assistant_sync_url` empty (so nothing is ever called), both pg_cron jobs (`zella_assistant_sync_safety`,
`zella_assistant_sync_orphans`) created inactive. Calls are served exactly as before (`zella_assistant_for_call`
`e4ca56fd` records `built`). Other switches unchanged. One change took effect at once: the knowledge base word cap per
plan and owner, admin or manager only approval; production had 0 active staff and 0 knowledge items.

**Edge functions.** The owner deployed `voice-rules` (v19), `assistant-sync` (v1, new) and `provider-deletions` (v9) from
`main` `d41813c10`. Read only after: all 16 deployed files equal that commit (`assistant-sync`'s `fake_vapi_testlib.ts`
is a test helper, not deployed). Before (rollback): `voice-rules` v18 was `a531040e8`; `provider-deletions` v8's exact
files were kept outside the repository.

**Not done, on purpose.** The rebuilt n8n `Zella Voice - Outbound Calls` workflow is not imported (the workflow is off;
it waits until calls go live). Setting `assistant_sync_url`, turning the jobs on, choosing a pilot and the switch are the
owner's own later steps (deploy steps 9 and 12, spec §7.3), after the evaluation set passes (AI-15).

**Tests** (isolated local test database): `ai_eval_runner` 38/0, `provider_deletions_assistant` ALL PASSED,
`provider_deletions_assistant_worker` ALL PASSED, `knowledge_cap` 47/0, `dedicated_receptionist` 59/0,
`assistant_sync_queue` 81/0, `dedicated_receptionist_calls` 45/0, `assistant_sync_worker` 45/0 (its end-to-end part only
with `deno test --no-check`: `_shared/body.ts`'s `setTimeout` type), `dedicated_receptionist_outbound` 30/0,
`assistant_sync_wake` 35/0; deno `assistant-sync` 20/0, `provider-deletions` 16/0, `voice-rules` 65/0;
`tests/lib/live_check.sh` PASS, 256 of 256 groups, 7,625 items.
