# Paused for payment mock-up (#682, #683, #702): how to open each state

The REAL business CRM (vite dev server, port 5182) from a local merge of #683 (on #682) and #702, never pushed:
`scratchpad/screen-team/wt-paused` (merge commit 03f7ccff, local only). Test data from an in-page stand-in
(`web/src/mockStub.js`, `web/src/crmMockData.js`); it answers only the fake host zlocal.supabase.co.
Server: PID of `vite --port 5182` (started by the UX writer). Words: `ux/paused-pattern-words.md` (FINAL sections).

Open `http://localhost:5182/app/<page>?role=<role>&reason=<reason>` (choices are kept for the visit):
- page: `today`, `callbacks`, `calendar`, `inbox`, `reviews`, `customers`, `settings/billing/invoices`
- role: `owner`, `admin`, `staff`
- reason: `past_due`, `paused_nonpayment`, `renewal_unpaid`, `unknown`, `uncollectible`
- `&paused=0`: after the payment (banner gone, actions back)
- `&stale=1`: the stop re-read fails after the first read (Invoices and payments shows the stale line after a minute)
- `&variant=d202`: option (b) for an uncollectible payment, D-202's support only alert (no checkout); without it,
  option (a), the D-217 checkout. The owner chooses.
- Look: Settings, Appearance (Zella Voice default; Glass shots included)

Shots (deviceScaleFactor 2, 360 and 1280, Central Time): `mockups/paused/shots/` (56). Names:
`<look>-<page>-<role>-<reason>[-extra]-<width>.png`. No sideways scroll, no console errors in any.

Not in this mock-up (say so to the owner):
- the person drawer's opt outs only mode, the Inbox selects' disabled state with its line, and the fallback number's
  narrow control (designed; not drawn here);
- social replies: no CRM screen lists them today, so only the review reply held state is shown;
- pages for the follow up PR (decision c), e.g. Reviews' Add a review and Connect Google, still show;
- the checkout's figures are the stand-in's, and "Pay $249 and resume" goes nowhere (the server side is being
  designed by payments lead 2); the old unpaid charge question (owner-reviewer) is open with main.
