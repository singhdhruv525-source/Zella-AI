## **User description**
## Purpose

Owner order (5 Dec 2026): "remove where the name exist, where ever", and "yes do that" to the repository attribution setting. Rules: `REL-11` (no AI model names in commits, code, docs or PRs) and `AI-19` (model, voice and provider names come from settings, never hard-coded).

## What changed

**1. Repository setting.** `.claude/settings.json` (new): `{"attribution": {"commit": "", "pr": ""}}`. Claude Code sessions in this repository no longer add their own attribution line, which named a model.

**2. n8n workers read the model only from settings (`AI-19`).**
- `n8n/src/knowledge-draft-plan.js`, `n8n/src/review-draft-plan.js`: no fallback model. Without `knowledge_ai_model` / `review_ai_model` the step throws a clear error ("... is not set in platform settings; no AI draft was requested"). Nothing is sent to the AI, and the workflow's Failure Alert raises a platform alert (`AUT-9`). Never a silent fallback.
- `n8n/workflows/zella-call-intelligence.json`: the same for `call_intel_model`. `build.mjs` does not generate this workflow, so its Code node was changed in the file itself. **Owner decision D-198 (5 Dec 2026):** this hand edit is allowed as a one-time exception to `AUT-6`, because the workflow has no source file. Checked: `node n8n/src/build.mjs` does not write this file and leaves it byte for byte unchanged, so a rebuild can't undo or change the edit. Held follow-up: give the workflow a source file in `n8n/src`. Recorded in the `docs/ARCHITECTURE.md` decisions table and `docs/MEMORY.md`.
- `n8n/workflows/zella-knowledge.json`, `n8n/workflows/zella-review-replies.json`: rebuilt with `node n8n/src/build.mjs`. The rebuild changed only those two Code nodes, one line each (`AUT-8`).
- `n8n/test.mjs`: new cases for a missing, null, empty or blank model in all three steps. The fixtures use `test-model`.
- The database claim functions already hand out no AI work without a model (`sql/zella_model_defaults.sql`, applied 14 Nov 2026). **So in practice the planners' refusal does not run and no alert is raised:** a live AI feature with no model setting waits silently today. The fix belongs in the database (`NN-6`, `ARC-3`) and needs its own migration; it is recorded as an open problem in `docs/MEMORY.md` (CodeAnt review of b51b67d6).

**3. The last model ids in production's functions: a new migration, not applied.**
I checked a copy of production's state (baseline plus `sql/MANIFEST`) on the isolated Postgres. Only one function still writes model ids: `zella_assistant_config`, in its list of models the voice provider offers. The hard-coded defaults in `sql/baseline` (for example `call_intel_model`) were already removed in production by `sql/zella_model_defaults.sql`. So the migration covers only the list:
- `sql/zella_voice_model_list.sql` (new): the list comes from the platform setting `voice_llm_vapi_models` (a JSON array of model ids).
  - A listed model is accepted as before.
  - An unlisted model, or no model, gets the same problem as before.
  - A missing, empty or malformed list (any element that is not a string model id, checked each time the function reads it) adds "voice_llm_vapi_models is not set or not valid (a JSON array of the model ids the voice provider offers)", and `ready_to_send` is false. It fails closed.
  - The file names no model. It patches production's body by pattern and archives the original in `zella_function_archive`.
  - md5 version guard: `36ba7105...` before, `6e2b1446...` after (`DB-3`). Read committed and the `zella_schema_change` lock. Safe to run twice.
  - Stable error codes: `SETTING_MISSING` (the list setting is absent or malformed, or `voice_llm_model` is missing or blank), `SETTING_MISMATCH` (the `voice_llm_model` in use is not on the list), `VERSION_MISMATCH`, `ISOLATION_REQUIRED`.
- `sql/rollback/zella_voice_model_list_rollback.sql` (new): restores production's exact definition from the archive. It refuses if the function changed since. **Note:** the restored definition writes the model ids in its body again. That is the exact rollback; the ids come from the database archive, not from this repository.
- `tests/voice_model_list/pre_apply_check.sql` (new): a read only check for production, true/false only. It checks that the list setting exists and is valid, that it holds the model in use, that `voice_llm_model` exists, and that the function is the expected version.
- `tests/voice_model_list/run.sh` (new): the test.
- The `platform_settings` rows are configuration data and are not changed. The owner adds `voice_llm_vapi_models` before applying (`docs/admin/DEPLOY_ORDER.md`).

**4. Docs and fixtures.**
- Prose: `docs/PROJECT_STATE.md`, `docs/VOICE_RELIABILITY.md`, `n8n/GO-LIVE.md`.
- Fixtures: `tests/assistant/delivery_test.sql`, `tests/calls/contrast_matrix.mjs`, `tests/e2e/scenarios.mjs`, `tests/features/languages_test.sql`, `tests/voice-reliability/phase4_test.sql`, `tests/voice-reliability/run_all.sh`.
  - A ready assistant reads an accepted model from the function's own list while production writes one there, as `tests/model_defaults/run.sh` already does. Otherwise it uses `test-llm-model` on `voice_llm_vapi_models`.
  - The "unlisted model" case uses `test-unlisted-model`.
- Samples: `tests/vapi/test-saloon-assistant.json` and `docs/vapi-test-assistant.generated.json` use `test-llm-model` (`SEC-4`).
- Records: `docs/SCHEMA_STATUS.md`, `docs/admin/DEPLOY_ORDER.md` (new section), `docs/ARCHITECTURE.md` ("Model names live in settings, never in code"), `docs/MEMORY.md` (open problem: what still holds model ids, and why).

## Files changed (26)

`.claude/settings.json`, `docs/ARCHITECTURE.md`, `docs/MEMORY.md`, `docs/PROJECT_STATE.md`, `docs/SCHEMA_STATUS.md`, `docs/VOICE_RELIABILITY.md`, `docs/admin/DEPLOY_ORDER.md`, `docs/vapi-test-assistant.generated.json`, `n8n/GO-LIVE.md`, `n8n/src/knowledge-draft-plan.js`, `n8n/src/review-draft-plan.js`, `n8n/test.mjs`, `n8n/workflows/zella-call-intelligence.json`, `n8n/workflows/zella-knowledge.json`, `n8n/workflows/zella-review-replies.json`, `sql/rollback/zella_voice_model_list_rollback.sql`, `sql/zella_voice_model_list.sql`, `tests/assistant/delivery_test.sql`, `tests/calls/contrast_matrix.mjs`, `tests/e2e/scenarios.mjs`, `tests/features/languages_test.sql`, `tests/vapi/test-saloon-assistant.json`, `tests/voice-reliability/phase4_test.sql`, `tests/voice-reliability/run_all.sh`, `tests/voice_model_list/pre_apply_check.sql`, `tests/voice_model_list/run.sh`.

## Tests (isolated Postgres and local only; written first, `QA-3`)

| Check | Result |
|---|---|
| `node n8n/test.mjs` | Before the change: 478 passed, 3 failed (the new cases). After: **481 passed, 0 failed** |
| `tests/voice_model_list/run.sh` | Without the migration: 22 failed. With it: **42 PASS, ALL PASSED** (after the CodeAnt fixes in b51b67d6, where 11 failed first, and e9e004e4, where 4 failed first) (apply twice, refusals, fails closed, exact rollback twice, re-apply, refusal on drift, isolation, read only pre-apply check) |
| `tests/assistant/run.sh` (changed fixture) | **5 PASS, ALL PASSED** |
| `tests/security/run.sh` | **59 PASS, ALL PASSED** (22 test files) |
| `python3 sql/rollback/validate.py` on the new rollback | pass |
| PR #279's `scripts/check-model-names.mjs --base origin/main` | 4 commits, 0 errors, 0 warnings |
| Contrast matrix and e2e settings SQL, evaluated from the `.mjs` files | each resolves to an accepted model on a copy of production's state |

All database runs used `znm_` databases. Each was dropped by exact name after use.

**Not run:**
- `tests/calls/run.sh` and `tests/e2e/run.sh`: they stop local servers with `pkill -f` and use fixed ports shared with other agents. Their settings SQL was checked as above.
- `tests/voice-reliability/run_all.sh` and `tests/features/run.sh`: the voice reliability build fails on `main` before any of these changes ("zella_ai_voice does not reproduce the live body"), and features needs its database. The edited `phase4_test.sql` block was parsed on Postgres.
- Web lint, build and unit tests, and edge function checks: no web or edge function file changed.

## Production impact

**Migration not applied; owner approval needed (`NN-4`).** No live switch, workflow, edge function or setting was changed. Before applying, the owner adds `voice_llm_vapi_models` (the ids the function lists today) and runs the read only pre-apply check (`docs/admin/DEPLOY_ORDER.md`, "Voice model list from settings"). The n8n change reaches n8n only when the owner approves syncing those three workflows. The four AI features are off in production, and the database already sends no AI work without a model.

## Rollback

- Migration: `sql/rollback/run.sh sql/rollback/zella_voice_model_list_rollback.sql ...` gives back production's exact definition, which writes the model ids in its body again.
- n8n and docs: revert the commits.
- `.claude/settings.json`: delete the file.

## Not changed, and why

- **Scope: AI language model names only.** `zella_assistant_config` still writes its speech catalogs (transcriber models and languages, text to speech models, checked provider names). That is an `AI-19` gap for a separate change, recorded in `docs/MEMORY.md`, `docs/ARCHITECTURE.md` and the migration header.
- **No alert for a missing model setting** (see section 2). **Owner decision (5 Dec 2026): a held follow-up, not part of this PR.** It needs a database migration of its own, ordered with the pending `sql/zella_business_clock.sql` and `sql/zella_dispatch_response.sql`.
- `sql/baseline/*`: production's snapshot, kept exact (as instructed).
- The applied migration files `sql/zella_brain.sql`, `sql/zella_call_intelligence.sql`, `sql/zella_knowledge_automation.sql`, `sql/zella_reviews.sql`, `sql/zella_spam_protection.sql` and `sql/zella_voice_assistant.sql`. `DB-7` says never edit an applied migration. `tests/voice-reliability` rebuilds production's function bodies from these files and checks their md5. **Owner decision (5 Dec 2026): these applied migration files stay unchanged, as history.**
- `web/supabase/functions/owner-provision-business/safety_test.ts:118`: the regex that checks no model name appears in safety wording. It needs the family names to work. Removing them would weaken the test (`QA-2`).
- Old commit messages: untouched. A history rewrite would need the owner's separate approval (`REL-6`).

Rule IDs: `REL-11`, `AI-19`, `AUT-6`, `AUT-8`, `AUT-9`, `DB-3`, `DB-4`, `DB-7`, `NN-4`, `QA-2`, `QA-3`, `SEC-4`, `ARC-11`.

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN

_Generated by [Claude Code](https://claude.ai/code)_


___

## **CodeAnt-AI Description**
Use platform settings for AI models and fail safely when they are missing

### What Changed
- Knowledge drafts, review replies, and call summaries now use only their configured platform model. If it is missing or blank, no AI request is sent; the workflow fails with a clear error and raises an alert, leaving the work waiting or keeping the review’s standard reply.
- Added a migration to read the voice provider’s supported model list from platform settings and block assistant delivery if the list is missing or invalid. The migration is not applied, so this behavior is not active in production yet.
- Repository commits and pull requests no longer receive automatic attribution lines.

### Impact
`✅ No AI requests with missing model settings`
`✅ Alerts when background AI model settings are missing`
`✅ Voice assistant blocked by a missing or invalid model list after migration`
<details><summary><strong>💡 Usage Guide</strong></summary>

### Checking Your Pull Request
Every time you make a pull request, our system automatically looks through it. We check for security issues, mistakes in how you're setting up your infrastructure, and common code problems. We do this to make sure your changes are solid and won't cause any trouble later.

### Talking to CodeAnt AI
Got a question or need a hand with something in your pull request? You can easily get in touch with CodeAnt AI right here. Just type the following in a comment on your pull request, and replace "Your question here" with whatever you want to ask:
<pre>
<code>@codeant-ai ask: Your question here</code>
</pre>
This lets you have a chat with CodeAnt AI about your pull request, making it easier to understand and improve your code.

#### Example
<pre>
<code>@codeant-ai ask: Can you suggest a safer alternative to storing this secret?</code>
</pre>

### Preserve Org Learnings with CodeAnt
You can record team preferences so CodeAnt AI applies them in future reviews. Reply directly to the specific CodeAnt AI suggestion (in the same thread) and replace "Your feedback here" with your input:
<pre>
<code>@codeant-ai: Your feedback here</code>
</pre>
This helps CodeAnt AI learn and adapt to your team's coding style and standards.

#### Example
<pre>
<code>@codeant-ai: Do not flag unused imports.</code>
</pre>

### Retrigger review
Ask CodeAnt AI to review the PR again, by typing:
<pre>
<code>@codeant-ai: review</code>
</pre>

### Check Your Repository Health
To analyze the health of your code repository, visit our dashboard at [https://app.codeant.ai](https://app.codeant.ai). This tool helps you identify potential issues and areas for improvement in your codebase, ensuring your repository maintains high standards of code health.

</details>


---
_Generated by [Claude Code](https://claude.ai/code)_
