# 21 Dec 2026: the Help assistant page, built (D-346)

- **What:** the owner approved the Help assistant mock-ups ("yes"). The page is built: Operations, Help assistant
  (`/help-assistant`, beside Support, `support.manage`) with Knowledge (the library; one article's draft, preview,
  Publish and Archive for a Zella Voice owner with a confirmation, versions and Restore), Behavior (the settings, 44px
  switch rows, the model, the protected rules always on) and Test (the answer and the articles used). ARCHITECTURE
  §10.22.12, PRODUCT §8.11.
- **Built, not applied or deployed:** `sql/zella_help_assistant_admin.sql` (after `zella_support_chat`; rollback
  `sql/rollback/zella_help_assistant_admin_rollback.sql`): the model picker and its save limited to the approved values
  of the text workers' AI settings (`zella_assistant_model_keys()`), and `zella_admin_assistant_test_begin`, the Test
  tab's server step. The `support-assistant` function's Test mode (`{ mode: "test" }`).
- **Fixed on the way:** the Help chat file's model list took every value of every AI model setting, a provider's name and
  the voice models included, so an owner could have picked something the Messages API can't run. The new file narrows it.
- **Proven:** `tests/help_assistant_admin/run.sh` (isolated database, 36 checks); the function's Deno tests with a fake
  provider (Test mode: the admin's own sign-in, permissions, rate limit, the rules before any call, no business data,
  not set up, failures); web unit tests. **Not proven:** a real AI call.
- **Lesson:** a heading that takes focus on mount shows the browser's focus ring in a screenshot opened straight at the
  editor; the page focuses the heading only when the editor was opened from the list.
