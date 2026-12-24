# The CRM's Messages page (23 Dec 2026)

- Built on `claude/crm-messages` from the CRM base, not pushed, not deployed: one page for texts, emails and social messages (D-353; ARCHITECTURE §18.4b). `sql/zella_crm_messages.sql` is built, not applied; it goes
  before the web app. Local tests and a browser with a made up session; not on staging, nothing sent.
- **Found on the way:** a viewer could reply, take over, assign, note and mark read through the database (`zella_inbox_conv` checked
  membership only), although section 27 says read only. The file closes it.
- **Found on the way:** a conversation over 300 messages showed its oldest 300, not its newest. It now shows the newest 100 and loads
  earlier ones on request.
- **Found on the way:** a reply whose answer got lost was shown as an error, so pressing Send again could send it twice. Each send now
  has its own id and the server counts it once.
- **Found on the way:** the menu's Messages count also counted call conversations and ones linked to a call, which the page didn't
  show. One rule now, tested in the browser code and in the database: a message that isn't a call, handed over and not closed.
- Lesson: supabase-js doesn't throw when the network fails. It answers `status: 0` with an empty `code`, so "no answer" and "refused"
  must be told apart by the database's own error code (`sendOutcome`, `web/src/messages/messageModel.js`).
- Left as it was: social messages can be read but not answered in the CRM (`zella_meta_staff_reply` exists on the server).
- **Redesigned the same day** in the Calls layout after the owner approved the mock-up (D-369): To do, All, Suggested, Failed, Spam.
- **Found on the way:** without AI texting a customer's text never became a conversation (`zella_ai_text_enqueue_trg` stops first), so it
  was only in the notice. `sql/zella_message_suggestions.sql` fixes it, with the suggestions themselves. Messages isn't complete without it.
- Photos from customers aren't shown yet (the carrier's picture messages aren't stored); that is its own job, last.
- Lesson: "who waits" was worked out in four places by slightly different rules. It is one column of the row now, worked out by the database.

- **Call, Text and Email from this device follow the consent record too (24 Dec 2026, review of #998, NN-8).** These open the staff member's own phone or mail app, so no server check runs. They now show only once the customer's consent records have loaded and hold no opt out, read as `zella_consent_latest` reads them (the customer's own records and their number's and address's; an opt out first at the same moment). The reply box and New message read the same way. Other pages' Call buttons still read only the customer's own switches.
