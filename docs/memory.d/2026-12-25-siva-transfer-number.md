# 25 Dec 2026: the Siva page and the number calls are transferred to

- **What was wrong (audit, proven on a copy; live since `sql/zella_siva_page.sql` was applied on 25 Dec 2026, no customers yet).** A call is transferred to
  `escalation_rules.transfer_number`, else to the older `transfer_to.phone` (`zella_transfer_destination`). The Siva page's check, `zella_validate_agent_config`, looked at
  `transfer_number` only. `zella_admin_routing_save` leaves it empty when an admin saves call routing without changing the number shown, with transfers on. Such a business was told
  "Enter the number calls are transferred to." for every change: it could publish nothing from the Siva page, not even the receptionist's name, and could not save its booking rules
  (`NOT_VALID`). The page showed an empty "Transfer to", and the Overview "Transfers: Off", while calls were transferred. `tests/e2e` scenario 6 stops there on production now.
- **What changed.** Built on `claude/siva-transfer-number`, not applied: `sql/zella_siva_transfer_number.sql`, three functions and no rows.
  `zella_validate_agent_config` checks the number a call would really use, by the same rule and order; with neither number, transfers that are on are refused with the same sentence;
  the US number check is on that number, only when it changed from what is live. `zella_siva_page` shows that number in what is live and in the draft, as `zella_admin_routing_get`
  does for an admin. `zella_siva_draft_save` keeps it where it is when it comes back unchanged, as `zella_admin_routing_save` does.
- **Why the save is in it.** The page sends back everything it shows. Without the third function a change of name alone wrote the shown number into `transfer_number`, and the
  owners got the "transfer number changed" email (M25) for a number nobody changed; a number in `transfer_to.phone` from before the US rule was then refused. Both seen on a copy.
- **Lesson.** A rule that two functions keep is written once and read by both, or tested together: the check on the page was written from the page's own field, not from what a
  call does. A new check on saved settings is tried on every shape the other writers leave (setup, the admin's call routing, a script), not only on what the page itself writes.
- **Still open.** Emptying the field on the page while `transfer_to.phone` holds the number changes nothing: calls still use it and the page shows it again; the switch stops transfers. With the admin's route
  "fallback" and no transfer number at all, calls go to the fallback number and the page still asks for a transfer number. Settings' "Passing calls to a person" line
  (`web/src/BusinessSettings.jsx`) reads `transfer_number` only. None is changed here.
