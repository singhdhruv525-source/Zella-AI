# 16 Dec 2026: two way AI texting built to the owner's answers (D-313, D-314)

- **Built on `claude/two-way-texting` (from the texting session's work, main merged in), nothing applied, deployed or
  texted:** the server rules (`sql/zella_ai_texting.sql`), the reply worker (`n8n/workflows/zella-ai-text-replies.json`),
  the Automations step's load and save actions (`owner-provision-business`), tests and a load test.
- **The owner's answers (D-314):** replies day and night, saying when closed; an unknown number saved as a new lead; the
  AI answers every text, a keyword rule's own reply left to it while it really answers (STOP, START, HELP untouched);
  the rollback switches it off and keeps every text and conversation.
- **Event based (the owner's rule):** the reply worker is woken through the same n8n address, secret and master switch
  as every other worker (`zella_dispatch_ai_text_replies`); the wake trigger and the safety net job are created off.
- **Load (isolated copy, 16 Dec 2026):** 50 businesses, 200 texts at once: queued in about 0.5 s, cleared in about 2.4 s,
  the AI's own time left out; one reply per text.
- **Open:** the CRM inbox for texting is a mock-up only (`/dev/mockups/crm-text-inbox`, in the CRM's frame); the owner said not to build it now (16 Dec 2026), and today's CRM inbox already shows the AI's messages, Take over and Hand back; REQ-MSG-46 (moving the next
  call attempt to a time the customer gives) and email replies aren't built; `after: zella_pricing_v12` goes into the
  deploy order file once #758 merges (the deploy order script refuses it before); the Custom plan's texting switch on
  the plan step comes with the Plan and pricing branch.

## In n8n (16 Dec 2026)

The reply worker is in the live n8n instance as "Zella Voice - AI Text Replies", built from
`n8n/workflows/zella-ai-text-replies.json` (same 13 steps, links and settings). It is **off and not published**: no
run can start. It uses the existing gateway secret and Supabase service role keys. The two AI steps have no key
yet, the same as the other AI workers. Before it can run, the owner must approve, each on its own: adding the AI key in
n8n, applying `zella_ai_texting` to production, publishing the workflow, then the wake trigger, the safety net job,
`ai_texting_live` and each business's switch. Nothing was texted and no customer data was used.
