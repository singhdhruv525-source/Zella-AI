=== #689
2026-12-05T17:52:12Z
Answer:
- **[P2] Make D5 unambiguously inactive — `docs/BILLING_EMAILS.md:85`**  
  D5 is described as retired, but the row still specifies an email sent “day 5 with no payment” and marks it mandatory. The general test below also says every email’s triggering event sends exactly one. That conflicts with retiring the day-5 path and could lead to the obsolete pause email being kept. Remove D5 from the active email matrix, or clearly mark it historical and add a test that it is never queued.


=== #693
2026-12-05T17:54:09Z
Answer:
- **[P2] Make the proposed AI-20 wording match the emergency decisions** — `docs/DECISIONS.md:1112`  
  “Either way” says the business gets an emergency alert even when the on-call person answers. D-83 requires the alert and callback when nobody answers; D-81 separately covers the case where passing calls are off. The proposal also lists only D-81 and D-83, although D-95 and D-108 assign AI-20 requirements for preserving emergency wording and priority on the single callback. Please distinguish the answered and unanswered cases and include those callback requirements.

- **[P2] Include D-192 in the proposed COM-4 update** — `docs/DECISIONS.md:1101`  
  D-192 is explicitly tied to COM-4 but is absent from this proposal. The rulebook currently does not say that an explicit staff reschedule of a callback with exhausted attempts starts a new sequence, while an AI or worker reschedule must not reset attempts. As written, approving the proposed COM-4 text would leave that decided behavior out of the rulebook.


=== #699
2026-12-05T17:52:33Z
Answer:
- **[P2] Add a production path for D4, or don’t claim it is implemented** — `web/supabase/functions/_shared/businessEmails.js:765–773`  
  This changes D4’s wording and requires `autoPayOn: true`, but no SQL or other production code queues a D4 intent; there is also no D4 SMS producer. The new test manually inserts a D4 intent, so it verifies rendering and queueing of that fixture, not that a real final notice is ever generated. As written, owners will never receive D4, even when automatic payment is on. Add the producer with the automatic-payment check (including the intended SMS path), or document D4 as unavailable rather than describing it as a notice that is sent conditionally.


=== #704
2026-12-05T17:40:56Z
Answer:
- **[P1] Keep the switch check valid through the email dispatch** — `web/supabase/functions/staff-invite/logic.ts:144-145`  
  For resends, the code treats `resendStep`’s `{ live: true }` as the final check and skips `emailGate`. But `zella_staff_invite_resend` holds its shared advisory lock only for the RPC transaction; that lock is released before the function calls Supabase Auth. A switch-off can therefore wait for the RPC, commit after it returns, and still happen **before** the email is handed to Auth. The resend has already consumed its limits and re-dated the invitation, and the email is then sent with the switch off—contrary to D-187/D-199. Coordinate switch-off with in-flight dispatches, or otherwise make the final switch decision cover the actual dispatch boundary; a check that ends when the RPC returns leaves this race open.


=== #715
2026-12-05T17:52:50Z
Answer:
- **[P1] Prevent stale queued messages from bypassing destination checks** — `sql/zella_dispatch_destination.sql:150-157`  
  When a customer is deleted, the `ON DELETE SET NULL` foreign key updates `customer_id` on its messages. For an already-queued row, this code treats that cleanup as the same customer and returns early because the destination is unchanged. The row remains queued even though its destination may not belong to an active business member, so a worker can still send it. The same gap applies when a customer’s phone/email or a member’s contact details or active status change after a message is queued: those source-record changes don’t invoke this guard. Revalidate at the actual claim/dispatch boundary, or otherwise ensure such queued rows become non-sendable when their verified destination changes.


