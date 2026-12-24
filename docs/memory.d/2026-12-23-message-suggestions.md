# Suggested replies, and every text in its conversation (23 Dec 2026)

- D-369 (owner): with AI texting Siva answers by itself and a person can take over; otherwise it only suggests, for every business. The server part and the
  worker file are built on `claude/message-suggestions`, not pushed, not applied, switched off. Local tests and a fake AI only; no real AI was asked.
- **Found on the way:** without AI texting, a customer's text never became a conversation. It was in the text log and the owner's notice, but not in Messages.
  Now every text is filed. Production had no inbound texts yet, so nothing was missed (read only check).
- **Found on the way:** two texts at once from a new number could make two customers, and a number shared by two customers made a new one with every text. One
  lock and one rule now: the customer with the newest text conversation.
- **Found on the way:** a text the receptionist ended without an answer (allowance used, plan ended) stayed the receptionist's, so nobody was told to answer. It becomes the team's now.
- While `ai_texting_live` or `sms_live` is off, new texts are the team's at once, so the AI's dry run no longer happens for them.
- **Found by the audit (24 Dec 2026):** junk texts from unknown numbers became leads. A flagged one, or one from a held number range, now waits under Spam
  without a customer; Not spam makes the lead. When the number becomes known in any way, its conversation, texts and incident get the customer, so
  merging and erasing hold them too.
- Lesson: a rule that runs after another trigger can't be asked for its answer; the new number's text asks the spam check itself, by the same rule.
- Lesson: one lock order (conversation, work item, suggestion), and an opt out never waits for anybody (`skip locked`).
- Not built: suggestions for emails and social messages; an evaluation set for suggestions.
