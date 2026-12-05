# Designer check of the R8 clickable mock-up (screen-team/mockups/R8/index.html) against design/R8.md

Looked at: `mockups/R8/shots/list-emails-off-{1280,360}.png` (and the file list of the other states: emails on, all,
invite pop-up, emailed, refused, empty, error, paused). Verdict: **2 must, 4 should** before main shows the owner.
The writer's two choices are accepted: status under the name on phones (no clipped pills), and Cancel invitation as a
44px danger text button.

## Must
1. **The mock-up uses a different look from the app.** It loads `tokens.css` + `components.css` only, so the primary
   button is mocha. The real admin loads `styles/zella-theme.css` too, where `--zella-primary` is #0B0F1A (near
   black): every primary button in the app is near black. The owner would approve a colour that won't ship. Load the
   same theme file the app loads (or say on the page that the button colour follows the app theme). (Main: the default theme is "Zella Voice", zella-theme.css; mocha is Classic. The mock-up is being rebuilt with it.)
2. **"Email failed ... Use Resend invitation." next to a disabled Resend invitation** (Ari Diaz row, emails off).
   A row must not tell the person to use a control that is off (UX-10). While emails are off, the failed row's line
   says the email didn't go out and that it can be resent once emails are on; the banner already says they're off.

## Should
1. **"Invitation emails are off." under every row's buttons** repeats the banner four times. Keep the banner as the one
   place for the switch; under a row show only a reason specific to that row ("You can resend at 2:47 PM."). The
   disabled buttons keep `aria-describedby` pointing at the banner's text instead.
2. **Status pill repeats the Sent time** ("Emailed Dec 4, 2:41 PM" in Status and "Dec 4, 2:41 PM" in Sent). Pill
   "Emailed", time only in Sent. Shorter pills also read better at 360.
3. **Card order:** the mock-up puts Invitations above Members; today's tab has Members first and R7 adds Change role
   there. Keep Members first unless the owner-reviewer asked for the swap.
4. Disabled "Resend invitation" text is very light at 1280; disabled controls are exempt from the 4.5:1 rule, but use
   the app's disabled button style (`owner-secondary-button:disabled`) rather than a custom grey so it matches every
   other disabled button.
