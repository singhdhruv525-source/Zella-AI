# 25 Dec 2026: the Siva page and the number calls are transferred to

- **What was wrong (audit, proven on a copy; live since `sql/zella_siva_page.sql` was applied on 25 Dec 2026, no customers yet).** A call is transferred to
  `escalation_rules.transfer_number`, else to the older `transfer_to.phone`, and to the fallback number instead while the route is "fallback" and there is one
  (`zella_transfer_destination`). The Siva page's check, `zella_validate_agent_config`, looked at `transfer_number` only. `zella_admin_routing_save` leaves it empty when an admin
  saves call routing without changing the number shown, and accepts the route "fallback" with no transfer number at all. Such a business was told "Enter the number calls are
  transferred to." for every change: it could publish nothing from the Siva page, not even the receptionist's name, and could not save its booking rules (`NOT_VALID`). The page
  showed an empty "Transfer to", the Overview "Transfers: Off" and Settings "Passing calls to a person: Off", while calls were transferred. `tests/e2e` scenario 6 stops there on
  production now.
- **What changed.** Built on `claude/siva-transfer-number`, not applied: `sql/zella_siva_transfer_number.sql`, three functions and no rows.
  - `zella_validate_agent_config` refuses transfers that are on only when a call would have no number to go to, by that function's rule and order. The rule is copied, not called:
    `zella_transfer_destination` answers for a call in progress from what is live (hours, the caller, who is on call) and marks the call, and a draft is not live. The file's guard
    pins its version, so a change of the rule stops the file. The fallback number is read from what is live, because a version never changes it. The US number check is as before.
  - `zella_siva_page` shows the business's own transfer number wherever it is held, in what is live and in the draft, as `zella_admin_routing_get` does for an admin.
    `zella_siva_draft_save` keeps it there when it comes back unchanged, as `zella_admin_routing_save` does.
  - The fallback number is never shown as the transfer number: an admin's own screen shows the two apart, with the route, and a number typed into that field would not move calls
    off the fallback route. The web app says it in words instead (`transferNumber` in `web/src/siva/sivaModel.js`, from what the server already returns): Settings' "Passing calls
    to a person" names the number calls go to, the Overview and the draft's rows say On, and Call rules says "Calls go to your own number".
- **Why the save is in it.** The page sends back everything it shows. Without the third function a change of name alone wrote the shown number into `transfer_number`, and the
  owners got the "transfer number changed" email (M25) for a number nobody changed; a number in `transfer_to.phone` from before the US rule was then refused. Both seen on a copy.
- **Lesson.** A rule that two functions keep is written once and read by both, or tested together: the check on the page was written from the page's own field, not from what a
  call does. A new check on saved settings is tried on every shape the other writers leave (setup, the admin's call routing, a script), not only on what the page itself writes.
- **A fallback number removed while the route depends on it (tried on a copy of production now, nothing changed for it).** A live business can't lose it: the admin's save answers
  `FALLBACK_NEEDS_NUMBER` while the route stays "fallback" and `FALLBACK_NUMBER_REQUIRED` with the route back on the transfer number, and the owner's own function only replaces a
  number. A business in setup can: the admin's save then needs the route back on the transfer number, which leaves transfers on with no number when there is no transfer number
  either. Only a write past those functions leaves the route "fallback" with no fallback number. In both, a call uses the transfer number if there is one; with none the caller
  hears that nobody can be connected and a message is offered (`no_valid_number`), and the Siva page refuses every publish until a number is entered. The route is
  also set to "fallback" without an admin, by `zella_detect_transfer_failures`, for a business that allowed it.
- **Still open.** Emptying the field on the page while `transfer_to.phone` holds the number changes nothing: calls still use it and the page shows it again; the switch stops
  transfers. An unchanged number that is not a US number is accepted as before, though no call is transferred to it.
