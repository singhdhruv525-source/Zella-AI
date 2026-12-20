# Self sign-up mock-up (20 Dec 2026)

The owner's handwritten flow (relayed by the PR session) is mocked up for approval, not built:
`/dev/mockups/su-0-demo` to `su-welcome` (full pages, website and app share them) and `/dev/mockups/admin-signups`,
`admin-signup-review`, `admin-signup-changes` (in the admin shell). Files: `web/src/dev/KitSelfSignup.jsx`,
`web/src/dev/KitSignupAdmin.jsx`, `web/src/dev/signup/`.

Decisions recorded: D-319 (website and app, same steps), D-320 (every self sign-up waits for an owner's approval; no
number until then; replaces the 4 Dec "first number at once" rule), D-321 (photo ID right after payment), D-322
(transfer at launch, by hand), D-323 (no call before payment: review, payment, then the checklist with the photo
ID, one test call of up to 2 minutes and the Zella Voice review; plan labels kept; a declined sign-up is refunded in
full, setup fee included, with the reason sent). Routes: `su-9-testcall` (the call on the checklist) replaces
`su-7-testcall`; `admin-signup-decline` added.

Owner's newer answer kept on the plan step: Custom shows no price, only "For enterprise needs, contact Zella Voice"
(D-318, drafted with the renewal checkout). The relayed notes still said "Custom from $2,499".

Prices, setup fees, allowances, add-ons, industries and voice names are production's (price list v11), read only.
The example business and the demo workspace are made up (BIZ-9).

**Update, same day (D-324):** the owner approved a new order, the same on the app and the website: welcome, account
(Apple, Google or an emailed code), a consent screen about calls, business, a quick receptionist, plan, review,
payment, then the checklist (ID, phone setup with a big keypad and the transfer tracker, one test call, the review),
then the welcome and the app's home with "Finish setting up" cards. The mock-up is phone first: routes `sua-*`
replace `su-*`; desktop shots kept for account, business, plan and payment.

The owner's Stitch file (scratchpad only, a reference) shaped the layout: industry tiles and a live greeting preview,
Import from your website with Fetch, five tones (Professional, Friendly, Warm, Casual, Premium) with a live sample and
custom instructions, the phone setup cards, a sticky full width button with a small back button, "Step X of N" with a
thin bar, uppercase section labels, large rounded cards. Not taken: its name ("Zella AI"), colours and fonts, the free
trial, compliance badges, its carrier, passwords and other sign in providers. The app's own look (D-58) is still open.

D-325: the app screens follow UXKIN references (1Password and Around sign up, Kin welcome, Google Gemini's voice picker,
1Password's plan choice, Revolut's add a card, Andante's account setup, Mozi's phone number entry), cited with links
in `web/src/dev/KitSelfSignup.jsx`; the desktop versions stay on the owner's shadcn UI Kit.
