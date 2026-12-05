# CRM redesign notes (design review, 5 Dec 2026)

Business CRM design issues found while reviewing open PRs. Per the owner's plan (conduct point 16), none of these was
changed: they wait for the CRM redesign. Screenshots: real Settings page (`BusinessSettingsPage` inside
`.ba-root .ba-main .ba-content`) with the app's global stylesheets in main.jsx order (index.css with tokens.css,
App.css, BusinessApp.css, CrmMotion.css, OwnerDashboard.css, OwnerPages.css, settings/settings.css, then every sheet
main.jsx imports), network stubbed, deviceScaleFactor 2. Light only (the app has no dark theme).

## Whole CRM (seen on every reviewed screen)
- Touch targets under 44px (UX-19): shared settings buttons (.zs-btn) are 36px tall on desktop; .ba-btn buttons
  ("Bring back", "Try again") 32px; settings inputs 38px on desktop; LoadState's "Try again" link is 60x20.
  At 360px most settings controls reach 44px. (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/289/real-after/ready-1280.png, /tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/291/real/failed-1280.png)
- A disabled primary "Save changes" (nothing changed yet) looks like a grey secondary button, so a form has no clear
  primary action until something is typed (UX-7). (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/289/real-after/ready-360.png)
- settings/settings.css uses raw sizes throughout (13.5px, 12.5px, 2px, 26px ...), not tokens (UX-13).
- Messages stack with no gap between a warning banner and an info banner (UX-13 spacing).
  (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/289/real-after/savedabove-360.png)

## #289 Auto reload (Settings > Billing and subscription > Auto reload)
- Field error "Your plan allows up to $200 a month" has no period; the hint under it says "... a month." (BRD-4
  consistency). (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/289/real-after/above-360.png)
- The hint turns into the red error in place, so the hint text disappears while the error shows.
- When the highest limit can't be read, Save is disabled with "Try again in a moment" but there is no retry button;
  only a page reload retries. (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/289/maxerror-360.png)
- Fixed on the branch (truthfulness, not visual): the raw code CAP_ABOVE_PLAN in the save bar, and "your plan's
  highest" for a limit the plan didn't set. Before: /tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/289/real-before/refused-1280.png, after: /tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/289/real-after/refused-1280.png.

## #291 Receptionist apology (Settings > AI receptionist > Voice and personality)
- "Booking rules (Zella Voice enforces these)" fieldset legend wraps to two lines at 360px and its second line sits
  on the box border. (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/291/real/failed-360.png)
- "Save and check" is a secondary (white) button although it is the form's one primary action (UX-7, one button
  hierarchy). (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/291/real/failed-1280.png)
- The apology banner uses the default .ba-banner look (amber warning colors) with role=status; it reads as a warning,
  which fits, but it has no icon or heading like other warnings. The "Calls can't use it" pill is danger red next to an
  amber banner: two tones for one problem.
- The versions list shows no "Live on calls" pill for earlier versions; only the published one has a status word.

## #274 Support access (Settings > Security and privacy > Audit history)
- "End it now" is 36px tall: .zs-access-action { min-height: 44px } loses to .zs-btn's height (UX-19).
  (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/274/open-1280.png, /tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/274/open-360.png)
- Confirm dialog buttons Cancel and "End it now" are 36px.
- Otherwise checked and fine: loading, error, not-applied, empty, open, staff (no action, says who can), ended,
  earlier list, confirm, saving (Escape blocked while working), refused (plain words, "Nothing changed"), success;
  focus trapped in the dialog, starts on Cancel, Escape returns focus to "End it now"; no sideways scroll at 360.

## #275 Stop a number move (Settings > Phone system > Phone numbers)
- "Stop the move" is 36px tall: .zs-move-action { min-height: 44px } loses to .zs-btn (UX-19). (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/275/held-360.png)
- settings.css additions use raw sizes: gap 2px, font-size 13.5px and 13px (13px is --zella-text-sm) (UX-13).
- Checked and fine: loading, error, empty (renders nothing), prepared, approved on hold, confirm (focus starts on
  Cancel, trapped, Escape returns to "Stop the move"), refused ("... Nothing changed."), success; no sideways scroll.

## #276 Texting registration, Send it again (Settings > SMS, email and messages > Messaging setup)
- "Send it again" is 36px tall although .zs-texting-action sets 44px (same .zs-btn override); the "Open" link-row
  button is 32px. (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/design-review-shots/276/rejected-360.png)
- settings.css additions use raw sizes: 13.5px, 12.5px, 13px font sizes and a 2px gap (UX-13).
- Step 2 says "Tap Send it again", which reads oddly on a desktop.
- Checked and fine: loading, error, not started, submitted, approved, needs a change (owner and staff), already
  asked, confirm, refused, success; status always has a word.

## #249 Phone call card, #248 emergency alert email, #235 tool policy (Calls, call details, Receptionist)
- Reviewed from the code only, not screenshotted in this pass. No truthfulness defect found: the emergency email
  section says checking, could not check (with Try again) or what was sent; the emergency setting is shown only when
  the server says it can be changed. #249 adds --zella-tap-min and --zella-tap-primary to tokens.css: the CRM redesign
  can use them everywhere a 44px literal is written today.

## #271 Reviews page and Google sign in, #212 Google profile wording
- Reviewed from the code only, not screenshotted in this pass. BusinessApp.css additions use raw spacing and sizes
  (gap 10px, 8px, 12px, 2px; padding 14px 16px, 10px 14px; margin 14px; font-size 13px and 12.5px) (UX-13).
- #212: the GOOGLE_PROFILE_NOT_VERIFIED message says what to do but not what happened or that nothing was saved
  (UX-10). #212 is replaced by the #265 to #271 series.

## #255 Record assignment (Records), #229
- Reviewed from the code only. Staff now see "Assigned to" as read-only text with the hint "An owner, admin or manager
  assigns work." Refusal words say "Nothing was saved." No visual change to note.

## #269 Owner export (public export link page and the owner's Settings card)
- The public link page (ExportLinkPage) is neither CRM nor admin; its new CSS uses raw spacing (18px, 4px) in
  OwnerPages.css. Left for the owner to place in the plan.
- "Your export has been mailed." is a pop-up title with a full stop.

- (closer B, 5 Dec 2026; CodeAnt nitpick on PR #275) The shared CRM confirm dialog (SettingsKit CrmConfirm, `.zs-dialog-foot .zs-btn`) has 34 to 36 px buttons; on phones they should be at least 44 px (UX-19). Shared by every CRM settings confirm, so fix it in the redesign, not per PR.
- (closer B, PR #276 nitpick) The shared LinkRows button (SettingsKit) is 32 px high on phones; it should be at least 44 px (UX-19). Fix in the redesign.
- (R12e, 5 Dec 2026) Failed payment banner (web/src/PaymentStopBanner.jsx) uses the shell's `ba-banner alert`; at 1280 the Pay now button wraps under the text and the banner stays visible on the Invoices page itself, where Pay now is redundant. The sidebar's "Test your AI receptionist" stays offered while paused for payment (a test call is forwarded too). Owner notification emails end "Open Zella to see the details." (server text in zella_claim_owner_emails, BRD-1: should read "Zella Voice"). Fix in the redesign.

## #702 Invoices and payments (Settings > Billing and subscription), seen at 08caad33
- 44px targets: Auto pay switch 44x26, Update card 36 tall, Pay now / View / Buy 32 tall (UX-19). Shots:
  /tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/screen-team/design/shots/702/crm-zella-sr-stopped-off-1280.png
- The Modal body text sits directly under the header divider at 1280 (no top padding).
  (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/screen-team/design/shots/702/crm-zella-sr-confirm-off-1280.png)
- "Couldn't check whether any callers are waiting" amber banner text measured 3.68:1 at 360.

## #683 Payment stop banner (CRM shell), seen at e1d6cb16e
- Whole banner body in danger red on pink; only the title needs the colour.
- At 360 the stop banner and the amber "Couldn't check whether any callers are waiting" banner stack with equal weight;
  one banner region, most urgent first.
  (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/r169/shots/r12e-today-owner-on-360.png)

## #271 Reviews page (Google card, chooser sheet), seen at fcd19ffdf
- Red focus ring around the bottom sheet's drag handle when the chooser opens (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/shots/google-profile/3-owner-choose-profile-360.png).
- "Disconnect" is a full-width danger outline button, the largest control on the connected card (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/shots/google-profile/4-owner-connected-360.png).

## Cross-cutting (5 Dec 2026)
- Resolved by main: near-black primary is the default "Zella Voice" theme (zella-theme.css); mocha is the Classic theme. Not an issue.
- #269 Data management export card: 'Open files' and 'Ask for an export' use .zs-btn (sm is 28px); give 44px targets on phones (CodeAnt design nitpick, 5 Dec 2026).

## Owner, 5 Dec 2026: the CRM redesign is industry based (conduct 29; BIZ-4, BIZ-10)
"Industry based design for the crm as well." When the CRM redesign starts (after the admin dashboard, conduct 16), the
CRM's look, modules, words, record types, Today cards and terminology come from the business's industry configuration,
never from an industry branch in code. Every item in these notes should be re-read against that: a fix is a change to
the shared component plus the industry configuration's values, not a per-page special case.
- #271 Reviews: focus starts on the bottom sheet's drag handle (red ring) when the profile chooser opens; Disconnect is a full-width danger outline, the card's most prominent control (designer should 1 and 2, 5 Dec 2026).
- #255 Records: form selects and inputs (BusinessApp.css `.ba-field` controls, `min-height: 38px`) are below the 44 px phone touch target (UX-19); the Assigned to picker inherits it. Shared CRM field style, so fix it once in the redesign (CodeAnt design nitpick, 5 Dec 2026).

- #704 D-187 (5 Dec 2026): the Team access "Invitation emails are off" pop-up uses the existing CRM Modal; at 1280 its Close and the header close are 36 px and 32 px tall (CRM ba-btn sizes, under 44 px, UX-19). For the redesign.

## #704 D-187 CRM pop-up (Team access, Send again while emails are off), cc6de57b
- "Zella Voice" breaks across two lines at 360 in the CRM Modal body; use a no-break space as the admin pop-ups do
  (`keepBrand`). (/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/r169e/shots704/d187-crm-360-light.png)

## Seen in the paused mock-up check (5 Dec 2026)
- 360 targets under 44px across CRM pages: tab chips 28px (Callbacks, Calendar, Inbox), "View calendar" 32px, Settings
  breadcrumb links 18px, settings search 34px.
- axe serious label-content-name-mismatch on the shell's business switcher (`pn-biz`) at 360.
