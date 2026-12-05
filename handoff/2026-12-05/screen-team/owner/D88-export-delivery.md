# Owner brief (step 1): deliver a whole business export to the business owner (D-88)

Reviewer: owner-reviewer, 5 Dec 2026. Read only; no code, no GitHub posts. This is the design, UX and build brief.

## Read first: most of D-88 is already built in an open PR

**#269** (`claude/export-owner-delivery`, head `b9a32aaa`, stacked on #258) builds D-88 and D-92 end to end, built
and not applied: owner-only request, Zella Voice owner approval, the V6 email with a one-time link minted at send time
(only its hash stored, the stored email copy masked), a public `/export` page with one "Download your export" button
(nothing served on GET, so mail scanners get nothing), 7-day expiry, each download audited, the CRM "Whole business
export" card and the "Your export has been mailed." pop-up, and the admin approval with an "Asked by" column. It
skipped the screen-team steps. **So this brief is not "build it from scratch"**: it is what #269 must still add or
change, plus the owner decisions it needs. The team should take #269 through design, UX writer and post-build check,
not start a new PR. #700 (purge expired export files) and #692 (end an export when a customer is erased) complete it.

## Docs read

- DECISIONS: **D-84** (a business's own export includes everything, sensitive industries too; transcripts and
  recordings only when its plan includes them; Zella Voice staff can never open it; every export audited), **D-88**
  (a Zella Voice owner *may* approve that it runs, never opens it; only the business owner who asked gets it, by a
  secure expiring email link; then sees "Your export has been mailed."; only the business owner can ask), **D-92**
  (one-click link, no extra sign-in, a Zella Voice page with one button, 7 days, one business and one export, hash
  only, removed from the stored email, each download audited), **D-132** (exports stay allowed while stopped for
  non-payment), **D-139** (erasure reaches export copies), D-13 and PRV-4 (a cancelled business: final export offer,
  data deleted 30 days after).
- Rulebook: P3, PRV-3, PRV-4, PRV-5, PRV-7, SEC-16, SEC-18, SEC-20, TEN-6, TEN-8, TEN-9, NN-1, NN-2, NN-3, ARC-8,
  ARC-10, UX-1, UX-2, UX-6, UX-10, BRD-5.
- ARCHITECTURE: REQ-LC-20 (exports), the privacy lifecycle diagram (Business cancels → Offer full export → 30 days →
  Delete).
- PRs: #258 (staff can never download; `export_download` removed; "Ready" not "Ready to download"), #269 (above),
  #700 (`export_file_purge_live`, off; files of expired, failed or erased exports deleted), #692 (a ready export ends
  at once when a customer is erased; one being made restarts).
- #269's screenshots (`docs/admin/screenshots/export-owner/`, `export-link/`) and `web/src/ownerExport.js` (the
  state words).

## 1. Who receives it, and how (decided; check #269 matches)

- **Only the business owner who asked** (D-88). Other owners of the same business see that one exists, not the
  address or the files (#269 does this). Admins, managers, staff, viewers: "Only the owner can ask for a whole business
  export." Zella Voice staff: never, by any path (D-84, #258).
- **By email**: a link to a Zella Voice page with one "Download your export" button, no extra sign-in, valid 7 days
  from sending (D-92). Never an attachment.
- **In the CRM too?** #269 also lets the owner who asked "Open files" in the app, signed in. D-88 and D-92 don't say
  this. Owner question Q1.

## 2. Security rules (MUST)

1. One business, one export, one action per link (SEC-16): the link opens only that export's files; a code for
   another business or export fails "both ways" (#269 tests this). Keep.
2. Expiry: 7 days from sending; the link also stops when the export ends (erased customer, #692), the files are
   purged (#700), or the person who asked is no longer an owner. Keep.
3. Stored as a hash only; the stored email copy has a dead placeholder; no log, outbox row or admin view holds a
   working link (NN-2 spirit, PRV-7). Keep.
4. Scanner-safe: nothing is served until the button is pressed (SEC-20). Keep.
5. **Second confirmation at request (SEC-18 names "data export")**: asking for a whole business export needs a fresh
   two-step code and a confirm that says what it contains ("Everything: customers, calls, messages, notes, files
   [and transcripts if your plan includes them]. It is emailed to o•••@example.com."). #269 doesn't show this; add it.
6. Audit: requested, approved or rejected, mailed, each download (time, never the code), ended for erasure, files
   deleted (#700). Visible to the business in its audit history (P3: they can see who touched their data).
7. Rate: one open export at a time, at most 3 a day (#269). Keep.
8. Email only through `email_live` (ARC-8, NN-3); while off, "No email was sent" and nothing claims it was mailed
   (UX-2). Keep.

## 3. Every state and its words (owner's screen in the CRM; the UX writer owns the final words)

| State | When | Words today in #269 (`ownerExport.js`) | Owner-reviewer note |
|---|---|---|---|
| Asked | after the owner asks | "Asked. It's waiting for Zella Voice to approve that it runs. Zella Voice never sees what's in it." | Fine; changes if Q2 removes approval. Add the time asked. |
| Preparing | approved or running | "Approved. It's being prepared. This can take a while for a large business." | Fine. |
| Ready, mailed | email sent or queued | "Ready. A link that downloads it for 7 days was mailed to {address}. You can also open it here." | Name the expiry date, not "7 days": "until Dec 12". Last sentence depends on Q1. |
| Ready, email off | dry run | "Ready. No email was sent. You can open it here, signed in, for 7 days." | Fine and honest; depends on Q1 (without in-app open, this export can't be reached). |
| **Downloaded** | after a download | **missing** | MUST add: "Downloaded Dec 6 at 2:14 PM." (and how many times). The owner must see whether someone used the link (forwarded email risk). |
| Expired | 7 days passed | "Its 7 days are over. Ask again if you need a new one." | Fine. |
| **Ended for erasure** | a customer was erased (#692) | **missing** (shows as Expired) | MUST: "Ended because a customer's records were erased. Ask again for a new export." Otherwise it looks like a bug. |
| **Restarted** | erasure while preparing (#692) | **missing** (back to Preparing) | SHOULD: "Started again after a customer's records were erased." |
| Failed | worker failed | "It couldn't be made. You can ask again." | Add whether support was told (OBS-2), and "Nothing was sent." |
| Rejected | a Zella Voice owner refused | "Zella Voice didn't approve this export. You can ask again or contact support." | Depends on Q2/Q3; must show the reason Zella Voice gave. |
| Files deleted | #700 purged them | **missing** | SHOULD: "Its files were deleted after it ended." |
| Pop-up | first sight after mailed | "Your export has been mailed." with the address and how long it works | Fine (D-88 exact words). |
| Download page | `/export` | "Download your export. Your Zella Voice export is ready. Press the button to get your files. The download is recorded in your business's audit log." | Fine. Expired/invalid link words: say what to do ("Ask for a new export in Settings, Security and privacy, Data management."). |

## 4. What else the owner needs (MUST unless marked)

1. **A cancelled business** must still be able to get its final export (PRV-4 lifecycle: "Business cancels → Offer
   full export → 30 days → Delete"). After cancellation, can the owner still sign in and ask? If not, the final
   export can't happen. Owner question Q4; the build must cover whatever is decided.
2. **The D-84 plan rule** (transcripts and recordings only when the plan includes them) has no applied plan field
   (#258, #269 both say so). Until it exists, the card must say exactly what is in the export, not "everything":
   "Everything except call transcripts and recordings." (BRD-5, UX-1). Owner question Q5.
3. **Admin approval screen** (Settings, Businesses, Data lifecycle): times in UTC; use the business's or the
   viewer's clock, labeled (DB-10). SHOULD.
4. **The files**: one file per table plus stored files. An owner wants one download. Owner question Q6.
5. Design: the `/export` page and the CRM card must follow the current DESIGN_SYSTEM (the CRM keeps its own pop-ups;
   the public page in the Zella Voice look). Designer to check; not an owner decision.

## 5. Owner questions (for main; options and my recommendation)

- **Q1. Besides the email link, may the owner who asked open the files in the CRM, signed in?** (a) yes (#269 today);
  (b) no, email link only (D-88's words). Recommendation: (a). It is the same person, signed in with two-step, and it
  is the only way to reach an export while email is off; the audit records it either way.
- **Q2. Does a Zella Voice owner have to approve every export?** D-88 says "may approve". (a) always (today, #269);
  (b) never: it runs at once, Zella Voice owners are told; (c) only above a size or for sensitive industries.
  Recommendation: (b). It is the business's own data (P3), the request already needs the owner and two-step, and an
  approval step makes Zella Voice a gatekeeper of a customer's data.
- **Q3. If approval stays, may Zella Voice reject a business's export, and why?** (a) only for a stated reason shown
  to the business (suspected account takeover, legal hold); (b) never reject, only delay with a reason. Recommendation:
  (a), with the reason shown and audited.
- **Q4. A cancelled business's final export:** (a) the owner can still sign in for 30 days to Data management only,
  and ask; (b) Zella Voice emails the owner a final export automatically at cancellation; (c) both. Recommendation:
  (a). No automatic emailing of all customer data.
- **Q5. Transcripts and recordings in exports until the plan field exists:** (a) leave them out and say so (today);
  (b) include transcripts for every plan now. Recommendation: (a) until the plan field is applied.
- **Q6. One file or many:** (a) one ZIP per export; (b) one file per table (today). Recommendation: (a), with a short
  "What's inside" text file.
- **Q7. Show downloads to the owner:** (a) "Downloaded {when}" on the card and a notice to the owner on the first
  download; (b) audit log only. Recommendation: (a). If the email was forwarded, the owner finds out.

## 6. Order for the team

1. Main asks Q1 to Q7.
2. Designer and UX writer take #269 (and #692's and #700's states) through the current design rule.
3. The #269 builder adds the second confirmation, the Downloaded and Ended-for-erasure states, the exact-contents
   wording and the decided answers.
4. Post-build check (designer and owner-reviewer), then CodeAnt.
