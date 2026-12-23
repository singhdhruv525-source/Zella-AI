# Plan: three email actions (4 Dec 2026)

Status: **approved by the owner (D-93, 4 Dec 2026; refined by D-234, 6 Dec 2026).** Nothing here is applied or
deployed. The owner approved building these three actions on 4 Dec 2026 and answered the open questions the same day
(see "Owner decisions" at the end). Each email button already opens the right area (PR #272), but the page can't do what the button says.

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

- **Database:** `_list` already decides who may see the grants. D-93 lets admins end access too, so a
  new version of `zella_support_access_close` (version guarded, exact rollback) also accepts an active admin of the
  business that owns the grant. The audit row says `by: owner` or `by: admin`.
- **Every open grant is listed.** `_list` returns only the 50 newest grants, so an open grant with 50 newer ones would
  be missing and couldn't be ended. The same file gives `_list` a new version (version guarded, exact rollback): every
  grant still open, open ones first, then the newest; who may list is unchanged. Built in #274
  (`sql/zella_support_access_admin_end.sql`).
- **Impersonation is not built now (D-93).** M14's button works for support access grants only. If C5 is built
  later, it is a new kind of grant in the same table, so the same list and button end it (`ARC-7`).
- **UI:** a "Support access" card at the top of Security and privacy > Audit history (the page both M13 and M14 open).
  - One row per grant: ticket, areas, reason, from and until on the business's clock, views, state as a word.
  - Open grants first. "End it now" on each open grant for owners and admins. The page is already owners and admins
    only; the server refuses anyone else anyway (`UX-3`).
  - Confirm dialog: "Support will lose access now. Their ticket stays open." Optional reason. Button disabled while
    working.
  - Success only after the server answers `changed: true`: "Support access ended." If `changed: false`: "It had
    already ended." `MFA_REQUIRED`: "Confirm with your sign-in code first", with a link to Account security.
    `NOT_ALLOWED`: "Only an owner or admin can end support access. Nothing changed."
  - Loading, empty ("Zella Voice support has no access to your account."), error and stale are separate states.
    A failed load never reads as "no access".
- **Phone (360 px):** grants as stacked cards, the action as a full width 44 px button at the bottom of each open
  card. UXKIN candidates found for the build PR to study: Tinder "Signing in using device verification"
  (j_qAU-tqYHroTF), TikTok "Turning off 2-step verification" (j_ghspZDcPJ_4S). The build PR names the ones used.

### Tests

- Database (new `tests/support_access_end/run.sh`, isolated Postgres): owner and admin close; manager, staff,
  viewer refused; an owner of business B can't close or list A's grant (`TEN-7`); closing twice is `changed: false`;
  an expired grant can't be closed; audit row written with `by: owner`.
- Web unit test: the card's state mapping (open, closed, expired, refused, failed load is not empty).
- Browser check at 360 and 1280, every role.

### Live steps that need the owner

- Applying `sql/zella_email_must.sql`, `sql/zella_support_access.sql` and then `sql/zella_support_access_admin_end.sql`
  (#274: admins may end access, and every open grant is listed) to production (`NN-4`).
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
    the number, the state, when the hold ends, when consent was recorded and the consent note. **Never** the
    receiving business's name or id (`TEN-8`): a consent note that names or identifies the receiving business (its
    name or id, `zella_number_move_note_names_receiver`) is withheld and returned as null, and the screen then shows
    the time only, with "Ask Zella Voice support for the details." (`web/src/settings/NumberMovesPanel.jsx`). Owners and admins (D-93), two step sign in when set up.
  - `zella_business_number_move_stop(p_move, p_reason)`: finds the business that owns the move (`from_business`), not
    one the caller names (`TEN-3`). Allowed for an active owner or admin of that business, any time until Zella Voice
    completes the move (prepared or approved, during or after the hold; D-93). Locks the row; cancels it with the same columns as the admin cancel; audits
    `telephony.number_move_stopped` on both businesses (`by: business`); raises a platform alert so a person follows
    up. Stopping twice changes nothing. Stable codes: `NOT_ALLOWED` and `NOT_STOPPABLE`. An unknown move answers `NOT_ALLOWED`, the same as another
    business's move, so the answer never tells whether a move exists (`SEC-14`); the screen treats both the same.
  - A stopped move is `cancelled`. Trying again needs the business's new consent: Zella Voice prepares a new move
    with a consent time after the stop (D-93). `zella_number_move_prepare` gets a new version that refuses consent not
    given after that number's last stop by its business (`CONSENT_BEFORE_STOP`). **D-234 (6 Dec 2026):** consent counts
    only if it is given after the stop. The admin form records consent to the minute, with no seconds, so consent typed
    for the stop's own minute may in fact predate the stop (stopped at 10:30:55, consent at 10:30:01): the consent's
    minute must come after the stop's minute (option A of the first draft): the new version refuses when
    `date_trunc('minute', stopped_at) + interval '1 minute' > consent_at`. Once the business has stopped a move of the
    number, a consent time ahead of now is refused too (`CONSENT_IN_FUTURE`; other numbers keep the 5 minutes ahead
    the admin form allows), so "the next minute" typed right after a stop can't pass without new consent. Built in
    `sql/zella_business_number_moves.sql` (merged, not applied, so changed in place, DB-7; `zella_number_move_prepare`
    md5 `4d7f021fdbd1f47066300e8941098dfb`); no screen change.
  - Version guarded against `zella_number_moves.sql`, exact rollback, safe to run twice.
- **UI (built, `web/src/settings/NumberMovesPanel.jsx`; no new words here, D-227):** on Phone system > Phone numbers,
  a card per open move, with steps that depend on its state. A `prepared` move has no hold date yet and shows "Waiting
  for approval", with no date. An `approved` move shows "Can't move before <hold end>" while the hold runs and "The hold
  ended <time>" after it. No step promises a move date, because the move happens only when Zella Voice completes it.
  Facts: when consent was recorded and the consent note, or, for a withheld note, "Ask Zella Voice support for
  the details." Button "Stop the move".
  - Confirm dialog (`SEC-18`): "The number stays with your business. Zella Voice will contact you." Reason optional.
  - Success after the server confirms: "Move stopped. The number stays yours." Refused: say why, nothing changed.
- **Phone (360 px):** the warning card full width above the list, the button full width. UXKIN candidates for the
  build PR: PayPal "Manage a profile" (j_lRqBug4k-ITE), Phantom "Transfer money" (j_g02EJT9kKhgR).

### Tests

- New `tests/business_number_moves/run.sh` (isolated Postgres): owner stops during the hold, admin stops before
  approval and after the hold; the move can't then be completed; manager, staff, viewer refused; old consent refused
  for a new move; consent a minute before the stop's minute and consent in the stop's own minute both refused, and
  consent in the minute after it accepted (D-234); right after a stop, consent for the next minute or 4 minutes
  ahead refused (`CONSENT_IN_FUTURE`), and a number with no stop still taking consent 2 minutes ahead; a
  consent note naming the receiving business returned as null; the receiving business can't see or stop it; another business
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
  status, dates, `rejection_reason` (what the carriers said, typed by an admin), provider reference. Its read policy
  (`texting_registrations_member_read`, `zella_is_member(business_id)`) lets **every** active member read the row,
  manager, staff and viewer included, which is more than D-93 and the §27 row allow. Only admins with `comms.manage` change it. **Nothing calls the carrier provider.**
- **No registration details are stored** (legal name, tax id, website, sample messages). The business's name,
  legal name and website are in Business information, which owners and admins already edit.
- `sql/zella_email_texting_registration.sql`: M10 to the owners on a rejection, with the carriers' words.
- The Messaging setup page shows only whether texts and emails are on. It doesn't read the registration.

### Smallest correct design

- **Owners and admins only read it (D-93, §27, `TEN-9`):** the resubmission migration (`sql/zella_texting_registration_send_again.sql`, built in #276 without this change, so the policy change is added there before it is applied) replaces the read policy with
  `texting_registrations_owner_admin_read`, `for select to authenticated using (public.zella_has_role(business_id,
  array['owner','admin']))`, never for `public`, so it can't apply to `anon` even if a grant changes (drop the member
  policy, create the new one, in one transaction). The rollback restores the member policy exactly, by name, command
  and roles, and a test compares the table's `pg_policies` rows before the apply and after the rollback.
  No other reader depends on the member policy: the admin reads, the email trigger, the texting sender
  (`zella_text_sender`) and the location go-live check are `security definer` and keep their own checks. No web code
  reads the table directly today.
- **Show what's wrong (no live step):** Messaging setup reads the business's own `texting_registrations` row through
  that policy; for a manager, staff or viewer the page shows nothing about the registration. States as words: Not started, Submitted, Approved, Needs a change. For Needs a
  change: what the carriers said, and the date.
- **Ask for a resubmission (D-93):** the business reads what the carriers said, fixes what it can in Business
  information, and taps "Send it again". That records the request with a new function
  `zella_texting_registration_request_fix(p_business, p_note)`:
  - owners and admins (D-93); only when the status is rejected; one open request at a time;
  - adds `fix_requested_at` and `fix_requested_by` to `texting_registrations` (expand only, `DB-6`);
  - audited (`comms.texting_registration_fix_requested`); raises a platform alert for the Zella Voice team.
  - The team resubmits to the carrier provider and records `submitted` with the existing admin function. The
    request is never cleared by hand: it is open only while the status is rejected **and** it is newer than that
    rejection (`fix_requested_at >= rejected_at`). Recording `submitted` closes it, and a later rejection allows a new
    one, so `zella_admin_set_texting_registration` needs no new version. Built in #276
    (`sql/zella_texting_registration_send_again.sql`, with `fix_note` for what the business says it changed).
- Success: "Sent to Zella Voice. We'll resubmit it and email you the result." Never "fixed" or "submitted" until
  an admin records it (`NN-11`, `UX-2`).
- **Phone (360 px):** status card first, carriers' words in a callout, one full width button. UXKIN candidate for the
  build PR: Tinder "Learning about photo verification" (j_9BZCaowERtNA).

### Tests

- `tests/texting_sender/run.sh` gains: owner and admin read their own row directly (`select` as `authenticated`);
  manager, staff and viewer read no row, `rejection_reason` included; another business's owner reads none of it
  (`TEN-7`); owner and admin request a fix; manager, staff, viewer refused; another
  business refused (`TEN-7`); refused unless rejected; twice is unchanged; audit and alert written; admin `submitted`
  clears it; rollback exact.
- Web unit test and browser check at 360 and 1280.

### Live steps that need the owner

- Applying `zella_texting_registration.sql`, `zella_email_texting_registration.sql` and the new file to production.
  The email file applies on top of main's `zella_texting_registration.sql`: #277 (merged 5 Dec 2026) moved its guard
  to main's `cced591a...` (see "Found while reading").
- Each resubmission to the carrier provider is done by the Zella Voice team by hand, as today. No provider
  integration (D-93).
- Deploying the web app.

### Dependencies

- #272 (link). PR #174's files are on main; see the surprise below.

---

## Found while reading (not fixed here)

- **Version mismatch, checked 5 Dec 2026 on an isolated database** (production's structure, then the email
  dependencies, then main's files in order): `sql/zella_texting_registration.sql` applies and leaves
  `zella_admin_set_texting_registration` at md5 `cced591ac6007dddb26ec1ca02f9e0b2`. `sql/zella_email_texting_registration.sql`
  then stops with `VERSION_MISMATCH`: it was written against `b82b84cf59ce7ed4452505ab06bbdd7a`, the version at
  00521174 on `claude/fix-texting-sender`. The two differ in one line: main records a submission date only when a
  submission is recorded; 00521174 filled it with `now()` on an approval or rejection. So M9 and M10 can't be applied
  from main as they were. Not fixed here; the M10 build does not need the email file. Fixed by #277 (merged 5 Dec
  2026): the email file's guard on main now expects `cced591a...`.
- §27 (role matrix) had no row for support access, number moves or texting registration. Added in this PR (D-93).

## Owner decisions (D-93, 4 Dec 2026)

These replace the open questions of the first draft.

1. Owners **and** admins of the business may use all three buttons.
2. A number move can be stopped any time until Zella Voice completes it. Trying again later needs the business's new
   consent. D-234 (6 Dec 2026, the main session's safer default, applied unless the owner objects): that consent counts
   only if it is given after the stop, so with consent recorded to the minute, only a minute after the stop's own minute.
3. "Fix the registration" means the business sees what the carriers said and taps "Send it again". The Zella Voice
   team resubmits by hand. No provider integration.
4. Impersonation is not built now. M14's button works for support access grants only.

The §27 role matrix has a row for each action (this PR).
