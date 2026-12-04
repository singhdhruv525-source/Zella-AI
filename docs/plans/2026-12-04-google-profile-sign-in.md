# Plan: Google sign-in to link a business's Google profile

Date: 4 Dec 2026. Status: **plan only, nothing built.** Replaces the approach in PR #212.
Owner decisions this plan follows (4 Dec 2026, `docs/MEMORY.md` "Rollbacks, legal hold, booking codes, Google profiles";
`docs/ARCHITECTURE.md` §23 "Google review profile" and §39 Google row): the business owner proves ownership by signing
in to Google; only a verified profile is linked and used for reviews and replies; the Business Profile API scope is
approved for businesses that connect (`PRV-8`, `VEN-6`). `reviews_live` stays off until this is done and the owner
turns it on.

Note: there is no D-87 row in `docs/ARCHITECTURE.md` on `main` yet (the last is D-82). Proposed text for it is in
"Docs to update" below; the owner adds it or approves it in the first build PR.

## What is wrong today (read-only findings)

- `sql/zella_reviews.sql` (in production; it is in `sql/baseline/`): `review_sources` has one row per business
  (`business_id` primary key) with a Google `account_id` and `location_id` typed by an owner or admin through
  `zella_review_source_save`. Only the format is checked (1 to 30 digits). Nothing proves the business owns that
  location, and nothing stops two businesses from saving the same location. Breaks `NN-1`, `TEN-4`, `TEN-11`.
- `n8n/workflows/zella-review-replies.json` uses one Zella Voice Google login for every business ("Zella Voice's Google
  account must be a manager of the profile"). So whatever location a business types, the workflow reads and replies with
  Zella Voice's rights, not the business's.
- `web/src/ReviewsPage.jsx` shows the two free-text number fields (`INVALID_GOOGLE_IDS`).
- PR #212 (`coderabbit/secure-google-profile-association/e1aaa7f4`, one commit `f6ba96bd`) adds
  `google_review_bindings` that a database operator fills by hand after checking ownership, and filters the claims to
  matching rows. It closes the hole but keeps the shared Google login and needs staff to run SQL (`TEN-6`). The owner
  chose sign-in instead. Worth keeping from #212: claims only see verified rows, and its test cases (a legacy typed row
  stays inert; account and location must both match).
- Side note, not in scope: `web/src/copy/liveSwitches.js` labels `reviews_live` "Review requests"; it actually controls
  reading Google reviews and posting approved replies. Reported for the owner, not changed here.

## 1. The user flow

1. On the Reviews page (or Settings > Integrations), the owner presses **Connect Google**.
2. Google's own sign-in page opens. The owner signs in with the Google account that owns the profile and allows
   Zella Voice to read the profile and reviews and post replies.
3. Google sends them back to Zella Voice. Zella Voice asks Google, with that owner's own permission, which Business
   Profiles the account manages, and shows the list: business name and address.
4. The owner picks their profile. Zella Voice links it to this business and shows "Connected as name@example.com.
   Linked to: Business name, street." Nothing is typed.
5. Reviews start coming in only once the owner has turned on `reviews_live` (live switch, `NN-3`). Replies are posted
   only after a person approves the exact words (unchanged, `AI-18`).

If something goes wrong the page says what happened, whether anything was saved, and what to do (`UX-10`): sign-in
cancelled, no profiles on that Google account, profile already linked to another business, Google sign-in expired.

## 2. Server design

**Layers (`ARC-2`, `ARC-3`, `NN-6`).** A new edge function `google-profile` only authenticates, talks to Google, and
reports. Every decision (who may connect, which locations may be linked, uniqueness, what the worker may do) is a
`zella_google_profile_*` database function.

**Sign-in (OAuth), following the calendar and mailbox pattern** (`sql/zella_oauth_states.sql`,
`sql/zella_business_email_mailbox.sql`, `calendar-connect`, `business-email`):

- `start`: the edge function checks the session first (`SEC-11`), then asks the database
  `zella_google_profile_can_connect(business)` as that person (active member with an allowed role, two-step sign-in
  done, business not suspended; Zella Voice staff never connect). It makes a random value, stores only its hash with
  `zella_oauth_state_issue` under a new provider `google_profile` (kept apart from `google` calendar and `gmail`), valid
  **5 minutes**, single use, bound to the person and the business. The signed state names the business, person,
  provider and value.
- **PKCE (S256):** the code verifier is derived on the server from the stored random value and a server secret, so no
  verifier is stored or sent to the browser. The Google URL carries only the challenge.
- `finish`: Google returns to the app; the app passes the code and state to the edge function with the same person's
  session. The function checks the signature, then `zella_oauth_state_consume` (same person, business, provider,
  unexpired, unused). Only then does it exchange the code (with the verifier), check the granted scope, and read the
  Google account's id and email from the ID token.
- Request size and rate limits per person and per business (`SEC-12`); every Google call has a 10 second limit and a
  plain failure answer (`BE-3`, `ARC-9`); Google's error text never reaches the page (`SEC-14`).

**Tokens (`SEC-1`, `SEC-2`).** The refresh token goes straight into Vault through a server-only function
(`zella_google_profile_connection_save`), which re-checks that the person still has the role. The browser never sees an
access or refresh token. Tokens never appear in logs, audit rows or errors (`PRV-7`, `DB-13`).

**The location list comes from Google, never typed.** Right after `finish`, the edge function lists the accounts and
locations the signed-in Google account can manage (Account Management and Business Information APIs), with Google's
verification state for each. It hands them to `zella_google_profile_candidates_save` (server only), which stores them for
30 minutes against this connection. The browser gets only names, addresses and opaque candidate ids. The owner's pick
calls `zella_google_profile_link(candidate_id)`, which checks: the candidate belongs to the caller's business and current
connection, has not expired, Google shows it as verified, and the person's role allows it.

**One location per business, unique across the platform (`TEN-5`, `TEN-10`).** A partial unique index on
`(provider, location_id)` for verified links means a location can be linked to only one business. A second business
trying it gets `LOCATION_LINKED_ELSEWHERE`, nothing changes, and the Zella Voice team gets an alert (it can mean a sale
of the business, an agency mix-up, or an attempt to take over). The team resolves it through an audited admin function,
never SQL (`TEN-6`).

**The worker uses the business's own token (`TEN-11`, `TEN-13`).** `zella_review_claim_fetch`, `zella_review_claim_posts`
and `zella_review_work_waiting` only return rows that are verified, with a connection in `connected` state. The n8n
workflow gets the token for one claimed item only (`zella_google_profile_credentials`, same shape as
`zella_business_email_mailbox_credentials`), exchanges it at Google's token endpoint, and calls Google with it. The
shared Zella Voice Google login is removed from the workflow. The workflow keeps no run data (a token passes through,
`AUT-10`). Workflow JSON is regenerated from `n8n/src/` (`AUT-6`).

**Failure states (`UX-1`, `AUT-4`).** Connection states: `connected`, `needs_reconnect`, `disconnected`.
- Google refuses the token (`invalid_grant`, 401, or the owner removed access in Google): the worker reports
  `zella_google_profile_refused`; the connection becomes `needs_reconnect`, claims stop, owners get one alert, and the
  page shows "Google sign-in expired. Connect again to keep reading reviews." Approved replies wait; nothing is dropped.
- Google is down or slow: normal retry with growing delay, owned by the database (`ARC-4`).
- The profile is no longer in the account's list, or no longer verified, on a later check: link set unverified, owners
  told.

**Disconnect and revoke.** The owner presses Disconnect, confirms (`UX-6`). The edge function calls
`zella_google_profile_disconnect`, which in one transaction marks the connection `disconnected`, unlinks the location,
deletes the Vault secret and returns the token once; the function then asks Google to revoke it. If Google's revoke fails,
the link is still removed on our side, the page says "Disconnected. Google did not confirm removing access; you can also
remove Zella Voice in your Google account settings.", and the team is alerted. Already imported reviews stay (they are
the business's data). What happens to approved, unposted replies is open question 3.

**Audit (`DB-13`, `SEC-18`).** Audit rows, never with tokens: `google_profile.connected` (Google email masked),
`google_profile.linked` (location id and title), `google_profile.link_refused` (reason, no other business's id shown to
the caller), `google_profile.disconnected`, `google_profile.revoke_failed`, `google_profile.token_refused`,
`google_profile.legacy_unverified` (one per migrated row).

**Remove the free-text entry.** `zella_review_source_save` loses its grant to signed-in users and answers
`USE_GOOGLE_SIGN_IN`; the form is removed from `ReviewsPage.jsx`. The function is dropped in a later release
(expand, then contract, `DB-6`).

## 3. Data model changes

One migration, `sql/zella_google_profile_sign_in.sql`, with header (`DB-1`), read committed, the `zella_schema_change`
lock, md5 version guards on every function it replaces (`DB-3`), safe to run twice (`DB-2`). The md5s are taken from the
production baseline, not from #212's text.

| Change | Detail |
|---|---|
| `oauth_states.provider` check | adds `google_profile`; `zella_oauth_state_issue` accepts it (exact edit, archived first) |
| new `google_profile_connections` | `id`, `business_id` (unique: one per business for now), `google_subject_hash` (sha256 of Google's account id), `google_email` (shown to the owner), `vault_secret_name`, `scopes`, `status` (`connected`, `needs_reconnect`, `disconnected`), `connected_by`, `connected_at`, `last_error`, `updated_at`; unique `(business_id, id)` for composite keys; RLS on, no browser writes, read through functions |
| new `google_profile_candidates` | `id`, `business_id`, `connection_id`, `account_id`, `location_id`, `title`, `address_line`, `google_verified`, `expires_at`; composite FK `(business_id, connection_id)`; server only; removed on link or expiry |
| `review_sources` new columns | `verification` (`unverified` default, or `google_sign_in`), `connection_id` (composite FK `(business_id, connection_id)`), `verified_at`, `location_title`; check: `google_sign_in` needs a connection; partial unique index on `(provider, location_id) where verification = 'google_sign_in'` |
| functions replaced | `zella_review_claim_fetch`, `zella_review_claim_posts`, `zella_review_work_waiting`, `zella_reviews_list`, `zella_review_decide`, `zella_review_ingest`, `zella_review_source_save` (each archived in `zella_function_archive` first) |
| new functions | `zella_google_profile_can_connect`, `_connection_save`, `_candidates_save`, `_candidates`, `_link`, `_disconnect`, `_revoke_result`, `_credentials`, `_refused`, `_status`; grants: the person-facing ones to `authenticated` with role checks inside, the rest `service_role` only (`SEC-6`, `SEC-7`) |
| indexes | on every new FK and on the claim filter (`DB-15`) |

**Rollback, `sql/rollback/zella_google_profile_sign_in_rollback.sql`, exact and idempotent (`NN-10`, `DB-4`):**
- refuses while `reviews_live` is on (so a restored old function can never post with the shared login);
- restores every replaced function from the archive and checks its md5; refuses with `ROLLBACK_DRIFT` if a replaced
  function changed since;
- restores the `oauth_states` check and deletes only unused `google_profile` sign-in rows;
- drops the new functions;
- keeps `google_profile_connections`, its Vault secrets and the new `review_sources` columns if they hold rows (the
  repo's usual rule: rollbacks never delete data); drops them only when empty. Run twice, it does nothing the second time.

Rehearsal: apply, roll back, apply again on the isolated Postgres with `tests/security/run.sh` (`DB-14`, `QA-5`).

## 4. Existing typed-in links

Recommendation: **mark every existing row `unverified` and unusable, delete nothing.**
- The migration leaves each row in place with `verification = 'unverified'`. Claims ignore it, so no review is read and
  no reply posted for it. Reviews already imported and their drafts stay.
- One audit row per migrated row, and one alert per business that had one: "Your Google profile needs to be confirmed.
  Sign in with Google to keep receiving reviews."
- The page shows the old location as "Not verified" with a Connect Google button. When the owner links a profile, the
  row becomes verified with the chosen location (same or different).
- Before applying, a read-only count of existing rows (and whether any two businesses share a location) goes in the
  apply request, so the owner knows who is affected (`DEC-2`).

## 5. Phone screens (D-82, `UX-21`, `UX-24`)

Screens, each with loading, empty, error and success states (`UX-1`), 44 px targets, tokens only:
1. Reviews, not connected: one primary action, Connect Google.
2. Returning from Google: "Checking with Google" (truthful wait, no fake success).
3. Choose your profile: list of name and address; profiles Google hasn't verified shown disabled with the reason;
   empty: "This Google account doesn't manage any Business Profiles. Sign in with the account that owns your profile."
4. Connected: Google account, linked profile, last read time, Disconnect.
5. Needs attention: sign-in expired (Reconnect); old link not verified; linked to another business (contact the
   Zella Voice team).
6. Disconnect confirmation: says what stops and what stays.

UXKIN references: found by search on 4 Dec 2026, **not yet studied**; the UI PR studies them with `get_journey`, keeps
only patterns (no branding, icons or copy, `NN-12`), and names the ones used:
- Verse, "Connecting streaming service" journey (`j_uUereqKaGtUT`): connect a third-party account.
- komoot, "Account Setup, confirmation" screen (`s_ZAMqcm-UiX8k`): connected confirmation.
- X, "Delete Account, confirmation" screen (`s_SkE2Hd-umjd7`): destructive confirmation for Disconnect.
- Searches still to run: "choose account", "sign in with Google permission", "connection error", "pick from list".

## 6. Tests (written first, `QA-3`; providers mocked, never real Google, `QA-1`)

Database (`tests/features/`, three-business security suite, `TEN-15`):
- Business B can't read A's connection, candidates or source, can't link A's candidate, can't disconnect A.
- Wrong role: viewer, staff, manager (and admin, depending on question 1) are refused `NOT_ALLOWED`; Zella Voice staff
  can't connect.
- Expired, replayed or reused state; state for another business, another person or another provider (`google`,
  `gmail`) refused; consume works exactly once.
- Location already linked to another business: `LOCATION_LINKED_ELSEWHERE`, nothing changed, alert raised; concurrent
  links of one location by two businesses: one wins (unique index).
- Candidate expired, from an old connection, or not Google-verified: refused.
- Legacy typed row: inert for fetch, post and waiting count; still listed as unverified; `zella_review_source_save`
  refused for signed-in users.
- Revoked token: `_refused` moves the connection to `needs_reconnect`, claims return nothing, one alert only, approved
  replies not lost.
- Disconnect: Vault secret gone, link removed, reviews kept, audit row written.
- `_credentials` returns a token only for a business with a live claim, never for another business.
- Rollback: refuses while `reviews_live` is on; restores exact md5s; run twice is a no-op.

Edge function (`deno test`, Google mocked): session checked first; state signature, expiry and replay; PKCE challenge
matches the verifier; wrong scope refused; Google timeouts give the plain error; no token in any response or log.

n8n (`node n8n/test.mjs`): each call uses only the claimed business's token; `invalid_grant` goes to `_refused`; the
shared credential is gone from the rebuilt workflow and the diff holds only intended changes (`AUT-8`).

Web (`node web/src/*.test.mjs`, browser checks at 360 and 1280): every state above, no free-text form, accessible names.

## 7. Live steps that need the owner (agents never do these, `NN-3`, `NN-4`)

1. Create the Google Cloud OAuth client for this feature (recommended: its own client, as the mailbox has), with the
   exact redirect URIs for production and staging.
2. Enable the Business Profile APIs on that project and request API access from Google (Google approves access to
   these APIs separately).
3. Google's OAuth app verification for the Business Profile scope (privacy policy, consent screen, demo video).
4. Enter the secrets: client id and secret as edge function secrets, and the n8n token-box credential. Agents never
   see the values (`SEC-1`).
5. Apply the migration (after a backup, `DB-5`), deploy `google-profile`, update the live workflow, deploy the web
   app: each one approved separately (`DEC-1`).
6. Remove Zella Voice's shared Google account as manager from every profile it was added to, once no business needs it.
7. Turn on `reviews_live`, one business first (`ARC-8`).

## 8. Open questions for the owner

1. Who may connect Google for a business? I recommend the business owner only, because the link lets Zella Voice post
   public replies in the business's name. Should admins be allowed too?
2. A business with several locations: for now, should each business link just one Google profile? I recommend one per
   business now, and one per location when Locations (§26) ships.
3. When the owner disconnects Google, what happens to replies that were approved but not yet posted? I recommend we
   mark them "Not posted: Google was disconnected" and keep every review already brought in. Or should they wait and
   post if the owner reconnects the same profile?
4. Google offers only one permission for this API ("manage your Business Profile"), and it allows more than reading
   reviews and posting replies. Zella Voice's code will only read the profile and reviews and post approved replies.
   Is that acceptable?
5. Which Google role must the person signing in have on the profile: owner only, or manager too? I recommend owner or
   manager, as long as Google shows the profile as verified.

## 9. Size and pull requests

About 2,000 changed lines in total, in four PRs, each with its docs (`AGT-8`) and in this order:

| PR | Contents | Rough size |
|---|---|---|
| 1 | Migration, rollback, database and security tests, D-87 row, `ARCHITECTURE.md`, `SCHEMA_STATUS.md`, `docs/admin/DEPLOY_ORDER.md` | 800 to 1,000 lines |
| 2 | `google-profile` edge function, shared OAuth helpers, Deno tests | 500 to 600 lines |
| 3 | n8n Review Replies: per-business token, shared login removed, workflow tests | 200 to 300 lines |
| 4 | Reviews page and phone screens, free-text form removed, copy, browser checks, UXKIN references named | 400 to 500 lines |

PR #212 can be closed once PR 1 merges (the owner closes it). `reviews_live` stays off through all four.

## Docs to update (in the build PRs)

- `docs/ARCHITECTURE.md`: D-87 (proposed: "Google review profiles are linked only by the business owner signing in to
  Google; the location comes from Google's list for that account, one business per location; tokens in Vault; the
  shared Zella Voice Google login is retired"), §10.13, §39 Google row, the reviews workflow description, `GET`
  endpoint table.
- `docs/SCHEMA_STATUS.md`, `docs/admin/DEPLOY_ORDER.md`, `docs/PRODUCT.md`, `n8n/GO-LIVE.md`. `docs/BACKEND_SCHEMA.md` only
  after the migration is applied.
