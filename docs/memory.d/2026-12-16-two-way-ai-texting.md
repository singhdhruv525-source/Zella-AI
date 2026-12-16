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

## One business's data never reaches another (owner, 16 Dec 2026)

The owner asked that one business's information never go to a second business. Two kinds of test now check this, both
on the isolated copy with a pretend AI (no real provider, nothing sent):

- `tests/ai_texting/load.sh` (200 texts, 50 businesses, claimed 10 at a time so businesses share each batch). Every AI
  message is in its own business's conversation and answers its own customer's text. Every reply goes to the number that
  texted that business, and is sent from that business's own number. No envelope carries another business's id, name or
  number. A planted mix-up (every reply naming one business) was caught: 196 of 200 flagged.
- `tests/ai_texting/run.sh`: while answering business A's text, the AI tries to look up, cancel and move business B's
  appointment and another A customer's appointment, also with B's id, B's customer's number and B's confirmation code in
  its arguments. Every try is refused and both appointments stay unchanged (117 pass, 0 fail).

Found while doing this: the booking safety checks of calls (D-18) also apply to texts. Looking up a booking needs the
name on it and its date; moving or cancelling needs the confirmation code. The AI's tool list did not ask for these,
so every booking change by text would have been refused. The tools and the AI's instructions now ask for them
(`n8n/src/ai-text-plan.js`, tested in `n8n/test.mjs`).

A queued reply stores the business's main phone as its "from" number, the same as a typed inbox reply. The number it is
really sent from is chosen when it is sent: the business's own texting number. Left as it is; worth tidying with the inbox.
