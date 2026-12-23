# Customer erasure, follow-up 4: other customers' links, and AI text replies

`sql/zella_erase_customer_other_refs.sql` (#698, D-139, D-232), with the owner's approval (NN-4), at read committed, right after
follow-up 3 (`zella_erase_customer_unkeyed_copies.sql`). Database only.

- Other customers' links to the erased customer end, their own data unchanged: an approval loses its approver, also one given through a
  relationship; an appointment, charge or plan loses its link to the erased customer's record; a relationship naming them is revoked.
- A consent the erased person gave for someone else stays valid and points at the emptied row (owner, 5 Dec 2026).
- The customer's recurring plans end. Saving a relationship, charge, plan or consent for an erased customer is refused (`CUSTOMER_ERASED`).
- A payment, a charge's status and ending a relationship or consent still go through, without their free text.
- The customer's AI text replies lose their handover note and tool log; one still waiting is cancelled.
- Check: the md5 of `pg_get_functiondef` is `21e77c47176b2020938e375f9801005b` for `zella_erase_customer_records`.

Rollback: `sql/rollback/zella_erase_customer_other_refs_rollback.sql`, before follow-up 3's. It refuses (`ROLLBACK_BLOCKED`, nothing
changed) while any erased customer exists, also one erased before this file: roll forward instead.

## Copies at providers (design note for the owner, not built)

Each provider needs its own deletion queue (like `provider_deletions` for Vapi) and its own switch, one at a time. What each allows must be
checked in its current documentation first.

1. Calendars (Google, Microsoft): both delete an event by id, and `calendar_sync_queue` already has a delete action.
2. Telnyx (texting and calls): recordings can be deleted by id; whether message text can must be confirmed with them.
3. n8n (automations): keep successful runs off and prune failed ones quickly (AUT-10). No per customer deletion then.
4. Resend (email): confirm whether one email's content can be deleted; if not, a shorter retention on the account.
5. Meta: a business generally can't delete what a person sent; WhatsApp media can be deleted by id. Mostly a disclosure.

For counsel: whether a law needs the requester's name and contact kept on `data_rights_requests`. D-139 clears them.
