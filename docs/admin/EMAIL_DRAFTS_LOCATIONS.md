# Location and number emails: draft wording for the owner

Status: **draft, not approved.** The owner approves message wording before any of it goes live (`COM-9`). Nothing is
sent today: every email waits in the platform outbox while `email_live` is off (`NN-3`, `ARC-8`).

How they are made (`sql/zella_location_emails.sql`): each change writes one email intent in the same transaction, keyed
per event, so a retried action never queues a second copy. The platform-emails worker writes each person's copy from the
shared catalogue (`web/supabase/functions/_shared/businessEmails.js`, codes P1 to P15 and the existing S7) in strict
mode: a missing fact holds the email instead of sending it with a gap. Dates and times are written on the location's own
clock, or the business's when the change is not about one location, with the zone in words ("4 Jan 2027 at 9:00 AM,
Chicago time"); never UTC (`AA21`). Recipients are always people of that business only (`TEN-7`).

The sample values below come from the catalogue's preview data. "Please confirm a charge" for a paid location belongs to
the billing work (`claude/location-number-billing`) and is not repeated here.

| Code | Email | Sent when | Subject | First line | To whom |
|---|---|---|---|---|---|
| S7 | Phone number connected (existing, reused) | a phone number is connected or moved | (555) 010 2040 is connected | (555) 010 2040 now rings through to Zella Voice. Make a test call to hear your AI receptionist. | The business owners |
| P1 | Location added | a new location is added and is setting up | Uptown is added and setting up | We added Uptown to Maple Street Dental. It isn't taking calls yet. | The business owners, and the admin who made the change |
| P2 | Extra location requested | a paid extra location is asked for | Your request for Uptown was sent | You asked for Uptown, an extra location for Maple Street Dental. The Zella Voice team will review it and email you either way. | The business owners, and the admin who made the change |
| P3 | Extra location not approved | a paid extra location request is declined | About your request for Uptown | We weren't able to approve Uptown as an extra location. Nothing was added and nothing will be charged. | The business owners, and the admin who made the change |
| P4 | Location is live | a location passes its go live checks and starts taking calls | Uptown is now answering calls | From now on, calls to (555) 010 2040 are answered for Uptown. | The business owners, and the admin who made the change |
| P5 | Location paused | a location is paused | Uptown is paused | Calls to Uptown are still answered. Callers hear it is closed for now and can leave a message, and no new bookings are taken there. | The business owners, and the admin who made the change |
| P6 | Location resumed | a paused location is resumed | Uptown is open again | Uptown is taking calls and bookings as usual again. | The business owners, and the admin who made the change |
| P7 | Location closed | a location is closed | Uptown is closed | Uptown is closed. Its history stays in Zella Voice. | The business owners, and the admin who made the change |
| P8 | Held number needs a choice | 7 days before a closed location's number hold ends | Choose what happens to (555) 010 2040 by 1 Feb 2027 | The number of Uptown, which is closed, is held until 1 Feb 2027. | The business owners |
| P9 | Held number decided | the owner keeps, moves or releases a closed location's number | What happens to (555) 010 2040 | (555) 010 2040 stays with Maple Street Dental and now answers for Downtown. | The business owners, and the admin who made the change |
| P10 | Main location changed | a different location becomes the main one | Your main location changed | Downtown is now the main location of Maple Street Dental. Before, it was Uptown. | The business owners, and the admin who made the change |
| P11 | New number ordered | a new number is ordered for a location | A new number for Uptown is ordered | We've asked for (555) 010 2040 for Uptown. Every number order is approved by Zella Voice first, and we'll email you when it's connected. | The business owners, and the admin who made the change |
| P12 | Forwarding verified | the setup test call to a forwarded location number passes | Forwarding for Uptown is verified | Our test call reached Uptown, so calls forwarded from (555) 010 2040 come through to Zella Voice. | The business owners, and the admin who made the change |
| P13 | Number moved | a number moves to or from this business | (555) 010 2040 now belongs to Maple Street Dental | (555) 010 2040 is now one of Maple Street Dental's numbers and answers for Uptown. | The owners of each business, each about its own side |
| P14 | Number released | a number is released | (555) 010 2040 was released | (555) 010 2040 is released and no longer belongs to Maple Street Dental. | The business owners |
| P15 | Your locations changed | where a team member works changes (sent only to that person) | Where you work changed | Jordan changed where you work at Maple Street Dental. | Only the person whose locations changed |

Questions for the owner:
- Dates follow the existing emails ("1 Feb 2027"); American usage would be "Feb 1, 2027". Change both at once, or keep?
- P2 says "Nothing is charged unless it is approved and goes live" (LO5). Confirm the wording with the billing emails.
- P13 never names the other business, on either side.
