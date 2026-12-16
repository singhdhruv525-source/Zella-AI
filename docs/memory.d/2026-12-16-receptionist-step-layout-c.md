# 16 Dec 2026: the AI receptionist step, layout C (owner: "go with summary rows", "i need voice crousel", "yes build it")

- **Built on `claude/setup-step4-receptionist-kit` (from `claude/setup-step2-plan`), nothing applied or deployed:**
  Identity and voice on the page with the same voice carousel as Settings > Voice; Conversation style, Allowed actions,
  Call transfer and escalation, and FAQs and policies as summary rows, each edited in a kit side panel
  (`wizard/ReceptionistStep.jsx`, `wizard/receptionistSummary.js`; the lists moved, unchanged, to
  `wizard/receptionistOptions.js`). Section names in business wording at the owner's request ("these words are not
  professional").
- **Owner decisions:** every business keeps every voice ("everyone have every voice"; the price list's AI voices row,
  Core 2, Nova 6, Apex 12, is not enforced); the "Reply to text messages" tick goes (texting replies are on the
  Automations step), and a business that already has `handle_sms` saved keeps it as it is (1 business on production,
  15 Dec 2026); knowledge size (Core 5,000 words, Nova 20,000, Apex 50,000) left for later, not shown or checked.
- **The voice sample line** (owner, 16 Dec 2026): "Hi, I'm Zella Voice, your AI receptionist. How can I help you
  today?" (Spanish to match), in `voice-sample/logic.ts`. Needs the `voice-sample` deploy (owner's approval). With
  `voice_samples_live` on (production, read 16 Dec 2026), each voice's new sample is made once on its first press.
- **Lesson:** a branch name I chose (`claude/setup-step4-receptionist`) was already used by merged PR #836; pushing it
  would have overwritten that branch. Check `git ls-remote` for a name before creating a branch.
- **Lesson:** a kit Sheet opens outside `.owner-app`, so the Settings styles (`.zs`) need `.wiz-sheet .zs` too
  (`settings/settings.css`).
- **Open:** "Open Automations" in the Allowed actions panel moves the wizard to the Automations step without saving
  this step first (the wizard's usual unsaved changes check applies).
- **AI model names (owner, 16 Dec 2026: "ai model name should be antropics"):** the AI model card (this step and the
  business page) shows an Anthropic model by Anthropic's product name: the listed name with its words capitalized, its
  version parts joined by a point and " by Anthropic" added (`business/aiModel.js` modelName); the saved value is unchanged. Production already uses
  Anthropic for calls (`voice_llm_provider`, read only 16 Dec 2026).
