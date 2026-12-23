# 15 Dec 2026: Create Business, automations by plan, and the plan right after Business (D-311)

- **Built on `claude/setup-step7-automations` (from `claude/setup-step6-team`), not applied, not deployed:** the
  automations step from the approved mock-up `create-automations` (`web/src/wizard/AutomationsStep.jsx`,
  `automationPlan.js`), Plan and pricing right after Business (`wizardProgress.js`, `wizard/groups.js`),
  `sql/zella_automation_plan_rules.sql` with its rollback and `tests/automation_plan_rules/run.sh`, and
  `owner-provision-business` (`automation_plan.ts`, the refusals in words).
- **Read on production first (read only):** price list v11 is published and names 44 automations in 8 packs; about 180 of
  the industries' own automations are in no pack (owner: on every plan); the automations save stored any timing and
  checked no plan; 0 automations had 3 call attempts or one of the three unpriced kinds switched on.
- **Lesson:** a pending file in the deploy queue (`sql/zella_call_attempts_cap.sql`) replaced the same function this
  change first touched. Check `docs/admin/deploy-order.d` for files touching a function before replacing it, and leave
  each change to one file (`ARC-7`); checked in deploy order: the cap file, then this one, then its rollback.
- **Lesson:** the wizard's phone rule makes every button 44px tall; the kit's switch, checkbox and link button are now
  exempt (`CreateBusinessWizard.css`), as they sit in a 44px row or inside a sentence.
- **Open:** what a downgrade does to automations already on; single automations bought one by one on Core; the price
  list's automations the app doesn't run yet; the preview's next step (CRM setup) needs its own fake answers to screenshot.
- **Two way AI texting on the step (owner, 15 Dec 2026, "ys build it"):** a card built from contract v2 of the two way
  texting session (Custom: set business by business) (`AiTextingCard.jsx`, `aiTexting.js`). It calls `setup_load_ai_texting` and `setup_save_ai_texting`
  on `owner-provision-business`; that session builds the functions and the server actions. Until they exist the card
  says it couldn't read the settings and the step still saves. Shown in the preview with invented answers only.
- **CodeAnt on #846 (six findings, 16 Dec 2026):** with no plan the read now names each automation's pack and lists the
  price list's packs (only Essentials included), and the step offers only the Essentials kinds when an answer has no
  automations map; an automation already on that the plan doesn't include stays on (the screen shows "Still on, not in
  the plan", can switch it off, never back on, and the save keeps it), and the plan rule checks one that is on again only
  when it moves to another pack (the setup save renames it to the wizard's own name); the recordings row says On or Off
  from `zella_recording_effective`, never assumed; the rollback also refuses a missing or changed plan trigger
  (`ROLLBACK_DRIFT`). D-311's words now say the price list wins for an industry automation it names (the salon and spa
  Membership renewal reminder is in Membership and package; seed `sql/zella_industry_presets_final.sql`, price list
  `sql/zella_pricing_v11.sql`). New md5s: the guard `02d155434eeefe8607f80878c5e79b94`, the read
  `230048b3d00da11cb334b934001e5a91`. Isolated database (`tests/automation_plan_rules/run.sh`: 7 new checks failed before
  the fix), local web tests.
- **Lesson:** inside a PL/pgSQL block, a table alias with the name of a record variable (`a`) is read as the variable, and
  a constant cast such as `'f()'::regprocedure` can fail at planning even behind a guard; use `to_regprocedure` there.
- **CodeAnt on #846 (nitpicks):** a plan refusal named a standard automation by its stored name ("Lead reactivation"),
  which matched no row on the step (its row is the kind, titled "Win back quiet customers"); the save now names a
  standard one by its kind (`namedByKind`, index.ts; Deno test). The wizard's step count is no longer written as a
  number in PRODUCT (the rail shows the steps this business has).
- **CodeAnt on #846 (16 Dec 2026, later review):** the plan rule now checks an automation that is on when it is moved
  to another business (the trigger also fires on `business_id`; the "stays on" shortcut needs the same business), and
  `zella_automation_pack` reads an automation's pack from the price list the business's plan was saved with (the
  current one with no plan), the same list `zella_plan_includes_pack` reads, so a business on a superseded list is never
  checked by the new list's packs. The suite now also runs `zella_apply_industry_defaults` on Core. A retry of the two
  way AI texting save that works clears the earlier refusal; the Businesses list's guess for a draft with only Business
  saved names Plan and pricing, not Owner. New md5s: the pack `ea1cf4e1b2bd03d4d0ffdcc8efebca94`, the guard
  `326479922bab73fb9664a23a7db28bfc`. Isolated database (`tests/automation_plan_rules/run.sh`: the two new refusal and
  older list checks failed before the fix), local web tests (two new, failed before the fix).
