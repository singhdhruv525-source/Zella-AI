# Re-check: #401 (daf95fe5), #602 (dd46f78a), #603 (95edb690)

Heads verified on GitHub. Shots read (real app CSS, 2x): `scratchpad/r169/shots/fix-401-numbers-off-1280.png`,
`fix-602-cancel-dialog-off-360.png`, `fix-603-orders-off-360.png` (and the file list of all 40 fix-* shots).

| Item | Result | Evidence |
|---|---|---|
| N1 counts vs lists | PASS | "2 numbers, 2 active" over 2 listed numbers ("2 numbers match"); "Orders and moves 1" over 1 listed order (603, 360) |
| N2 one "Ask to buy a number" | PASS | page head only; the card keeps "Ask to release a number" |
| N3 Orders table on phones | PASS | 360: each order is a card with labelled facts; Status and Decided visible |
| N4 no setting key | PASS | note says "AI and phone, Switches" as a link |
| #401 must 5 (cost, plan room) | moved by owner decision D-156 (plan room in #688, cost in its own PR) | not a #401 fail |
| #602 must 1 dismiss word | PASS | "Keep the order" / "Cancel the order" (danger), row "Cancel order" |
| #603 must 1 "Expired" | PASS | amber Pill "Expired" |
| #603 must 2 number still active | PASS | muted line under the Pill; Decided "No one, expired after 7 days" |

Verdict: **#401 PASS, #602 PASS, #603 PASS (0 must).**

## The Switches link inside the note (asked)
The 44px link makes its line taller than the others (uneven line spacing in the note at 360). Keep the 44px tap area
but not in the text flow: render it as a normal inline link (`ap-link` look, normal line height) and give it the tap
area with an absolutely positioned `::after` that extends it to `--zella-tap-min` tall (the same technique the payments
switch uses), so the line height stays even. Should, not must.

## Still open (should, not blocking)
N5 focus ring: withdrawn (the coral ring is the default theme's focus colour). N6 texting note above every view, Search
aria-disabled hint, switch to Orders after a request: still worth doing. Typed REQUEST stays with the owner (A1).
