# R8 mock-up: every design rule, item by item (designer check, FINAL: round 2)

File checked: `screen-team/mockups/R8/R8-staff-invitations-mockup.html` (self-contained; the app's index.css with
tokens.css, components.css, zella-theme.css, admin-polish.css inlined; `data-zella-theme="zella"`, the default theme).
Checked in Chromium (Playwright) at **360, 768 and 1280 px**; contrast measured at **1x** (computed colours against the
nearest opaque background, every visible text node outside the mock-up control bar); axe-core run on the page (bar
excluded); keyboard driven with Tab, Shift+Tab, Enter, Escape. States driven with the mock-up controls: emails off and
on, invitations, no invitations, loading, didn't load; invite pop-up; Resend and Cancel pop-ups from a row.
Script: `scratchpad/sr/tools/r8check.cjs`, log `scratchpad/sr/r8check.log`. Shots (2x):
`scratchpad/screen-team/design/shots/R8/r8-{ready,empty,error,loading}-{off,on}-{360,768,1280}.png`, `r8-invite-popup-{360,768,1280}.png`.
The control bar at the top ("Mock-up controls") is not part of the design and is excluded.

Result: round 1 had 4 fails (F1 to F4, below), fixed by the UX writer. **Round 2 (same script, log `scratchpad/sr/r8check2.log`): 0 fails** at 360, 768 and 1280: no sideways scroll, 0 texts under 4.5:1 at 1x, 0 targets under 44px, 0 axe findings, no console errors, in every state and in the pop-ups.

## docs/DESIGN_SYSTEM.md
| Rule | Result | Evidence |
|---|---|---|
| Tokens only (colours, type, spacing, radius, shadow) | PASS | Page styles use `var(--zella-*)`; the only inline style values are tokens (`gap: var(--zella-space-3)`, `color: var(--zella-danger)` on the cancel confirm) |
| Primary for the one main action; most buttons secondary | PASS | One `owner-primary-button` ("Invite a staff member", midnight #0B0F1A in the default theme); row actions secondary; Cancel invitation danger text |
| One button hierarchy | PASS | primary / secondary / danger text only |
| One dialog pattern | PASS | `owner-modal-overlay` + `owner-modal` `role=dialog aria-modal`, bottom sheet under 600px, same for all three pop-ups |
| One table pattern | PASS (round 2: cards up to 900px; 768 has no sideways scroll) | `owner-table`, phone cards (`owner-table--cards`) under 600px |
| One icon set | PASS | Material Symbols Outlined only (`mail` in the banner) |
| Status badges carry a word | PASS | Emailed, Saved, not emailed, Email failed, Expired, Canceled, Accepted |
| Pill colours mean the documented thing | PASS | Emailed info blue, Saved neutral, Email failed red, Accepted green |
| Spacing | PASS | card padding and gaps from `--zella-space-*`; banner, toggle line and table separated |
| Typography | PASS | Inter Tight headings (theme), card title 18px semibold, body 14px, secondary 13px |
| Motion quiet, stops for reduced motion | PASS | only the shared modal fade (components.css), which `prefers-reduced-motion` turns off |
| Phone: wide tables scroll inside themselves, never the page | PASS | round 2: card layout up to 900px, scroll width = viewport at 360, 768, 1280 |

## Rulebook UX-1 to UX-24
| Rule | Result | Evidence |
|---|---|---|
| UX-1 truthful states | PASS | loading, empty ("No invitations yet." + how), didn't load ("Invitations didn't load. Nothing changed." + Try again), each looks different; never "0" on a failure |
| UX-2 success only after the server | PASS | answers shown as past tense after the (simulated) answer; four outcomes distinct (emailed, sign in link, saved not emailed, saved but email failed) |
| UX-3 hidden = refused | PASS | disabled Resend stays visible (`aria-disabled`) with the reason; refusals shown in the pop-up |
| UX-4 no double actions | PASS | pop-up button disabled while working |
| UX-5 no lost work | PASS | Escape/Go back only; typed values kept on a refusal |
| UX-6 destructive says what's lost | PASS | Cancel invitation confirm says the link stops working; dismiss "Keep invitation" |
| UX-7 one primary action | PASS | one primary per screen and per pop-up |
| UX-8 urgent first | PASS | emails-off banner above the list; failed rows carry the red pill |
| UX-9 business's own words | PASS | "staff member", roles in plain words |
| UX-10 errors: what, saved?, next | PASS | empty submit: "Enter a full email address, like name@example.com. Nothing was saved." announced (role=alert) |
| UX-11 empty state teaches | PASS | "No invitations yet. Use Invite a staff member to add someone." |
| UX-12 safe defaults | PASS | role defaults to Staff |
| UX-13 tokens | PASS | as above |
| UX-14 status has a word | PASS | every pill has a word |
| UX-15 one pattern each | PASS | |
| UX-16 theme tokens resolve | PASS | default Zella Voice theme, no unresolved `var()` (no console errors at any width) |
| UX-17 keyboard, focus, dialogs | PASS | Tab order: Invite a staff member > Show closed (3) > Resend invitation > Cancel invitation (per row, in reading order); focus ring visible on every stop (theme `--zella-focus`); pop-up opens on Email; 25 Tabs stay inside (trapped); Escape closes the top layer and focus returns to the opener (Invite, Resend, Cancel each checked at 360/768/1280) |
| UX-18 accessible names, errors announced | PASS (round 2; F2 fixed: tab row uses `aria-current="page"`) | axe critical `aria-allowed-attr`: `<button aria-selected="true">People</button>` in the tab row. Everything else: labels on all fields, radios in a fieldset with legend, errors `role=alert` |
| UX-19 contrast 4.5:1, 44px targets, reduced motion | PASS (round 2; F3 fixed: tab buttons `min-height: var(--zella-tap-min)`) | contrast: 0 texts under 4.5:1 at 1x in every state and width. Targets: every R8 control 44px or more (role rows 56px); the tab row buttons are 32px tall (Overview 84x32, People 67x32, ...) |
| UX-20 automated a11y | PASS | round 2: axe 0 violations in every state, at every width |
| UX-21 360 and 1280+, no sideways page scroll | PASS (round 2, also 768) | at 768 the Invitations table is 1024px wide and the page scrolls sideways; the actions column is off screen |
| UX-22 performance | n/a | mock-up |
| UX-23 long lists | PASS | open by default, "Show closed (3)" |
| UX-24 phone layout | PASS | 360: header button full width, rows as cards, status under the name, actions full width under the facts, 44px |

## Rulebook BRD-1 to BRD-5
| Rule | Result | Evidence |
|---|---|---|
| BRD-1 "Zella Voice" in full | PASS | "Zella Voice admin" in Invited by |
| BRD-2 plain, calm | PASS | no hype, no exclamation marks |
| BRD-3 American English | PASS | "canceled", sentence case |
| BRD-4 one label per state / action | PASS (round 2: "Go back" on invite and Resend, "Keep invitation" only on Cancel; was F4) | pop-up dismiss words differ: invite pop-up "Cancel", Resend pop-up "Cancel", Cancel pop-up "Keep invitation". The owner-reviewer asked for one dismiss word across dialogs ("Go back", as the role dialog uses); the glossary keeps "Keep ..." only where the action is "Cancel ..." |
| BRD-5 no promises | PASS | "saved, not emailed" never says sent |

## Conduct point 14
| Item | Result |
|---|---|
| DESIGN_SYSTEM + Part 13 + Part 14 | PASS (all rows above) |
| Only tokens; existing components | PASS |
| Every state (loading, empty, error, stale, saving, refused, success) | PASS (stale: the list re-reads after each action; no stale view in this design) |
| Status always has a word | PASS |
| Keyboard and focus | PASS |
| Contrast 4.5:1 | PASS (0 failures at 1x) |
| 44px targets | PASS |
| 360 and 1280, no sideways scroll | PASS (and 768) |
| Business's own words; "Zella Voice" in full | PASS |

## Round 1 fails (all fixed in round 2)
- **F1 (UX-21, DESIGN_SYSTEM)** 768px: the table pushes the page sideways. Put the table in the shared
  `owner-table-wrap` (scrolls inside itself) or switch to the card layout up to 900px; actions must stay on screen.
- **F2 (UX-18, UX-20)** tab row: `aria-selected` on a plain button. Use `aria-current="page"` (links/buttons) or a real
  `role=tablist`/`role=tab`.
- **F3 (UX-19)** tab row buttons 32px tall: make them 44px (as the app's TopTabs on phones), or render the real tab
  row's look.
- **F4 (BRD-4)** one dismiss word: "Go back" on the invite and Resend pop-ups; keep "Keep invitation" only on the
  Cancel invitation pop-up (glossary rule).
