## Voice model list from settings (owner order, 5 Dec 2026; `REL-11`, `AI-19`)

`sql/zella_voice_model_list.sql` is built, not applied. It changes only where `zella_assistant_config` reads the list of
models the voice provider offers: from the platform setting `voice_llm_vapi_models` instead of its own body. Each step
needs the owner's approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. The owner adds the platform setting `voice_llm_vapi_models`: a JSON array of the model ids the function lists today
   (read from production; configuration data, so the ids are not written in the repository). It is read by nothing
   until step 3.
2. Read only: run `tests/voice_model_list/pre_apply_check.sql`. Every column must be true (the list exists, is a
   non-empty array of strings that are model ids, holds the `voice_llm_model` in use, which must be set and not blank, and the function is the expected version).
   Any false: stop and report (the file refuses anyway: `SETTING_MISSING`, `SETTING_MISMATCH` or `VERSION_MISMATCH`).
3. Apply `sql/zella_voice_model_list.sql`. Verify: `md5(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure))`
   is `6e2b144629b2d5b9adae64d2f0700e98`, and `zella_assistant_config` shows no new problem for a few businesses.
4. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_voice_model_list_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file), restores production's definition exactly
   from `zella_function_archive` (that definition writes the model ids in its body again). It refuses if the function
   changed since.
