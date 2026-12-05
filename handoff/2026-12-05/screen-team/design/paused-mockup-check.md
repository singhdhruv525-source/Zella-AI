# Check of the paused-for-payment mock-up (localhost:5182, wt-paused merge 03f7ccff), 5 Dec 2026

Against `design/paused-pattern.md` sections 1 to 10, the current DESIGN_SYSTEM.md (CRM look, CRM polish, Phone
navigation, writing guide) and UX/BRD. Script `scratchpad/sr/tools/pausedcheck.cjs` (log `scratchpad/sr/paused.log`
and the batch re-run): owner, admin, staff x Today, Callbacks, Calendar, Inbox, Reviews, Customers, Invoices and
payments x reasons (past_due, renewal_unpaid, uncollectible, d202 variant, after payment), at 360 and 1280. Shots read:
zella-settings-billing-invoices-owner-past_due-360, ...-uncollectible-variant-d202-360, zella-today-staff-past_due-360.

## Passes (measured)
- One paused message per screen in every case (banner, or the panel alert on Invoices and payments; never both).
- Staff/manager/viewer: D-152 sentence only, info tone, no kicker, no plan-billing words (the only "payments" hit on
  staff Today is the Revenue card's customer takings line, not plan billing). Receptionist card "Service paused".
- Owner: "Pay and resume" the banner's one primary; Invoices: the "Pay to resume" checkout, plan radios preselected
  ("Nova (your plan)"), whole-row labels 294x118 (radios) and 294x100 (add-ons), live "Total today", one primary
  "Pay $249 and resume"; Pay now on rows and the standalone Add ons card hidden. Admin: no primary, read only.
- Uncollectible: (a) the checkout; (b) d202 variant: D-202 words, Contact support the one primary, Update card hidden.
- No sideways scroll anywhere; 0 page errors; axe: nothing from the paused parts (the only serious finding is the
  CRM shell's business switcher `pn-biz` label mismatch, existing, to crm notes).

## Must fix
1. **"Pay $249 and resume" is 167x36 at 360** (UX-19; design section 9: full width, 48px `--zella-tap-primary`, the
   card's last block on a phone). Make it full width and 48px under 600px.

## Should / for the owner's attention
- Known gaps the owner should be told (already in INDEX.md): the person drawer's opt-out-only mode, the Inbox selects'
  disabled state, the fallback number's narrow control, social replies, unswept pages (Reviews still shows "Add a
  review" and "Connect Google" with a second primary on that page while paused: the follow-up PR, decision c).
- Existing CRM sizes under 44px at 360 (tab chips 28px, "View calendar" 32px, Settings breadcrumb links 18px): CRM
  redesign, logged.
Verdict: **1 must.**

## Round 2 (5 Dec 2026): 0 must
- Must 1 PASS: "Pay $249 and resume" measured 294x48 at 360 (full content width, `--zella-tap-primary`).
- Invoices and payments at 1280, owner, every reason and the d202 variant: one paused message, one primary, 0 errors.
**Verdict: PASS. Ready for the owner**, with the known gaps in INDEX.md stated to the owner.
