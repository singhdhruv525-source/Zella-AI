# Plan: three email actions (4 Dec 2026)

Status: plan only. Nothing here is built, applied or deployed. The owner approved building these three actions on
4 Dec 2026. Each email button already opens the right area (PR #272), but the page can't do what the button says.

| Email | Button | Opens (after #272) | Today the page can |
|---|---|---|---|
| M14 | End it now | `/app/settings/security/audit` | show the audit log only |
| M8 | Stop the move | `/app/settings/phone/numbers` | list the business's numbers only |
| M10 | Fix the registration | `/app/settings/messages/config` | show whether texts and emails are on |

Rules that shape every part: `NN-6` and `ARC-2` (the database decides), `TEN-3` and `TEN-9` (role checked in the
database against the business that owns the row), `DB-13` (audit), `SEC-18` (second confirmation), `UX-1`, `UX-2`,
`UX-6` (truthful states), `UX-3` (hidden is also refused), D-82 (phone layout from UXKIN references), `NN-3` and `NN-4`
(nothing live without the owner).

---

## 1. M14 "End it now": end Zella Voice support access

### What exists today

- `sql/zella_support_access.sql` (AA32, built, not applied): `support_access_grants` (one row per opening, ticket
  scoped, read only, 2 hours, can be closed early).
  - `zella_support_access_close(p_grant, p_reason)`: an active **owner** of the business, or the admin who opened it.
    Needs two step sign in when the person has it set up. Audited (`support.access_closed`). Closing twice changes
    nothing.
  - `zella_support_access_list(p_business)`: owners and admins, newest first, at most 50, with `state`
    (open, closed, expired) and the number of views.
  - M13 is queued when access opens.
- **Impersonation itself is not built** (C5, SUP-2). Nothing queues M14. Its button promises to end a session that
  can't exist yet.
- The business app never calls `zella_support_access_list` or `_close`. The Audit history page shows the log only.

### Smallest correct design

- **Database:** no new function for the grants. `_close` and `_list` already decide and audit. One change only if the
  owner answers question 1.1 with "admins too": a new version of `zella_support_access_close` (version guarded,
  exact rollback) that also accepts an active admin.
- **Impersonation later:** when C5 is built, it is a new kind of grant in the same table (for example an area
  `act_as`), so the same list and the same "End it now" end it. No second path (`ARC-7`).
- **UI:** a "Support access" card at the top of Security and privacy > Audit history (the page both M13 and M14 open).
  - One row per grant: ticket, areas, reason, from and until on the business's clock, views, state as a word.
  - Open grants first. "End it now" on each open grant, shown only to owners (or admins, per 1.1). Others see
    "Only an owner can end it." The server refuses anyway (`UX-3`).
  - Confirm dialog: "Support will lose access now. Their ticket stays open." Optional reason. Button disabled while
    working.
  - Success only after the server answers `changed: true`: "Support access ended." If `changed: false`: "It had
    already ended." `MFA_REQUIRED`: "Confirm with your sign-in code first", with a link to Account security.
    `NOT_ALLOWED`: "Only an owner can end support access. Nothing changed."
  - Loading, empty ("Zella Voice support has no access to your account."), error and stale are separate states.
    A failed load never reads as "no access".
- **Phone (360 px):** grants as stacked cards, the action as a full width 44 px button at the bottom of each open
  card. UXKIN candidates found for the build PR to study: Tinder "Signing in using device verification"
  (j_qAU-tqYHroTF), TikTok "Turning off 2-step verification" (j_ghspZDcPJ_4S). The build PR names the ones used.

### Tests

- Database (`tests/waiting_emails/run.sh`, M13 section, isolated Postgres): owner closes; admin, manager, staff,
  viewer refused; an owner of business B can't close or list A's grant (`TEN-7`); closing twice is `changed: false`;
  an expired grant can't be closed; audit row written with `by: owner`.
- Web unit test: the card's state mapping (open, closed, expired, refused, failed load is not empty).
- Browser check at 360 and 1280, every role.

### Live steps that need the owner

- Applying `sql/zella_email_must.sql` and `sql/zella_support_access.sql` to production (`NN-4`).
- Deploying the web app.

### Dependencies

- #272 (email links). Without it the M13 and M14 buttons open the wrong page.

---

## 2. M8 "Stop the move": the business stops a move of its number

### What exists today

- `sql/zella_number_moves.sql` (AA14, built, not applied): `number_moves` is platform owned and server only.
  - `zella_number_move_cancel(p_actor, p_move, p_reason)`: only the person who prepared it, or the owner or partner.
    It takes an actor id, so it is called with the service key from the admin app. **A business can't call it.**
  - `zella_number_moves(p_actor, p_limit)`: admin list, shows both businesses' names.
- `sql/zella_email_number_moves.sql`: M8 goes to the losing business's owners when a move is approved, at the start
  of the 24 hour hold.
- #266 (D-89, draft, on #263): a released number can go to another business only through a move.
- The business Phone numbers page lists numbers only. It can't see moves.

### Smallest correct design

- **Database:** a new file `sql/zella_business_number_moves.sql`, two functions, `authenticated` only:
  - `zella_business_number_moves(p_business)`: open moves of this business's own numbers (`from_business` only):
    the number, the state, when the hold ends, the consent as recorded. **Never** the receiving business's name or id
    (`TEN-8`). Owners and admins (per 2.1), two step sign in when set up.
  - `zella_business_number_move_stop(p_move, p_reason)`: finds the business that owns the move (`from_business`), not
    one the caller names (`TEN-3`). Allowed only for an active owner (or admin, per 2.1) of that business, and only in
    the states the owner chooses (2.2). Locks the row; cancels it with the same columns as the admin cancel; audits
    `telephony.number_move_stopped` on both businesses (`by: business`); raises a platform alert so a person follows
    up. Stopping twice changes nothing. Stable codes: `NOT_ALLOWED`, `NOT_FOUND`, `NOT_STOPPABLE`.
  - Version guarded against `zella_number_moves.sql`, exact rollback, safe to run twice.
- **UI:** on Phone system > Phone numbers, a warning card above the list when a move is open: "(555) 010-0123 moves
  on Dec 5, 2026, 3:00 PM ET." Facts: consent as recorded. Button "Stop the move".
  - Confirm dialog (`SEC-18`): "The number stays with your business. Zella Voice will contact you." Reason optional.
  - Success after the server confirms: "Move stopped. The number stays yours." Refused: say why, nothing changed.
- **Phone (360 px):** the warning card full width above the list, the button full width. UXKIN candidates for the
  build PR: PayPal "Manage a profile" (j_lRqBug4k-ITE), Phantom "Transfer money" (j_g02EJT9kKhgR).

### Tests

- New `tests/business_number_moves/run.sh` (isolated Postgres): owner stops during the hold; the move can't then be
  completed; admin, manager, staff, viewer per 2.1; the receiving business can't see or stop it; another business
  can't (`TEN-7`); never returns the receiving business; after completion refused; twice is unchanged; audit on both
  businesses; rollback exact.
- Existing `tests/aiphone_number_moves/run.sh` (42 checks) still passes.
- Web unit test and browser check at 360 and 1280.

### Live steps that need the owner

- Applying `zella_platform_approvers.sql`, `zella_number_moves.sql`, `zella_email_number_moves.sql` and the new file
  to production.
- Deploying the web app.

### Dependencies

- #272 (link). #263 and #266 if the owner wants released numbers covered too; the new file does not need them.

---

## 3. M10 "Fix the registration": texting registration needs a change

### What exists today

- `sql/zella_texting_registration.sql` (D1, built, not applied): `texting_registrations`, one row per business:
  status, dates, `rejection_reason` (what the carriers said, typed by an admin), provider reference. Members can read
  their own row. Only admins with `comms.manage` change it. **Nothing calls the carrier provider.**
- **No registration details are stored** (legal name, tax id, website, sample messages). The business's name,
  legal name and website are in Business information, which owners and admins already edit.
- `sql/zella_email_texting_registration.sql`: M10 to the owners on a rejection, with the carriers' words.
- The Messaging setup page shows only whether texts and emails are on. It doesn't read the registration.

### Smallest correct design

- **Show what's wrong (no live step):** Messaging setup reads the business's own `texting_registrations` row
  (row security already allows it). States as words: Not started, Submitted, Approved, Needs a change. For Needs a
  change: what the carriers said, and the date.
- **Ask for a resubmission:** a button "I've fixed it, send it again" opens Business information to correct the
  details, then records the request with a new function `zella_texting_registration_request_fix(p_business, p_note)`:
  - owners and admins (per 3.1); only when the status is rejected; one open request at a time;
  - adds `fix_requested_at` and `fix_requested_by` to `texting_registrations` (expand only, `DB-6`);
  - audited (`comms.texting_registration_fix_requested`); raises a platform alert for the Zella Voice team.
  - The team resubmits to the carrier provider and records `submitted` with the existing admin function, which
    clears the request.
- Success: "Sent to Zella Voice. We'll resubmit it and email you the result." Never "fixed" or "submitted" until
  an admin records it (`NN-11`, `UX-2`).
- **Phone (360 px):** status card first, carriers' words in a callout, one full width button. UXKIN candidate for the
  build PR: Tinder "Learning about photo verification" (j_9BZCaowERtNA).

### Tests

- `tests/texting_sender/run.sh` gains: owner and admin request a fix; manager, staff, viewer refused; another
  business refused (`TEN-7`); refused unless rejected; twice is unchanged; audit and alert written; admin `submitted`
  clears it; rollback exact.
- Web unit test and browser check at 360 and 1280.

### Live steps that need the owner

- Applying `zella_texting_registration.sql`, `zella_email_texting_registration.sql` and the new file to production.
- Each resubmission to the carrier provider is done by the Zella Voice team in the provider dashboard, as today.
- Deploying the web app.

### Dependencies

- #272 (link). PR #174's files are on main; see the surprise below.

---

## Found while reading (not fixed here)

- `sql/zella_email_texting_registration.sql` expects `zella_admin_set_texting_registration` with md5
  `b82b84cf59ce7ed4452505ab06bbdd7a` (the version on `claude/fix-texting-sender` at 00521174, which its tests use).
  `sql/zella_texting_registration.sql` on main guards for `cced591ac6007dddb26ec1ca02f9e0b2`. If they differ in
  practice, applying main's two files in order stops with `VERSION_MISMATCH`. Not run; needs a check on an isolated
  database before any apply.
- §27 (role matrix) has no row for support access, number moves or texting registration. The build PRs add them
  once the owner answers below.

## Open questions for the owner

1. Support access (M14)
   1. Who may end support access: the owner only (as built today), or admins too?
   2. Impersonation (acting as a team member) is not built. Should we build it now, or keep M14 unsent and make
      "End it now" work for support access only?
2. Number moves (M8)
   1. Who may stop a move: the owner only, or admins too?
   2. When can a move be stopped: only during the 24 hour hold, or also before it is approved (the business gets no
      email then) and after the hold until Zella Voice completes it?
   3. Once a business stops a move, can Zella Voice prepare it again, or does that need the business's new consent?
3. Texting registration (M10)
   1. Who may ask for a resubmission: the owner only, or admins too?
   2. Is it enough to show what's wrong and let the business ask us to resubmit, with the Zella Voice team doing the
      resubmission by hand? Or do you want the business to edit the submitted details and resubmit to the carrier
      provider itself? That is a live step with a new provider integration, and needs its own approval.
