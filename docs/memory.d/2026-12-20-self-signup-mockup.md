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

**Update, same day:** the owner called the phone screens "old look designs" and asked for modern iOS and Android. The
app's sign-up is redrawn in `web/src/dev/KitAppSignup.jsx` and `web/src/dev/signup/AppFrame.jsx`: one question or
decision per screen (business split into name, industry, location and locations; the receptionist into name, tone
and voice), iOS large titles, a back chevron and thin progress bar, a full width bottom button, bottom sheets for
pickers, native toggles and segmented controls, a big keypad, Apple Pay or Google Pay first; an Android (Material 3)
version of welcome, account, industry, voice, plan, payment, checklist and home. Routes `app-ios-*` and
`app-android-*`; the notes for the owner moved to `sua-notes`. The older phone routes are gone; the website keeps its
desktop routes.

Update, 20 Dec 2026 (owner: "make it more modern", then the React Native App Design plugin by UXKIN): the phone
screens were redone in a 2026 look (`web/src/dev/KitAppModern.jsx`): iOS Liquid Glass (frosted bars and sheets,
capsule buttons, big titles) and Android Material 3 Expressive, in two colour directions for decision 58: A, Zella
Voice midnight and coral pushed further (dark by design), and B, the Stitch palette (navy, yellow, teal, ivory, Plus
Jakarta Sans and Inter from Google Fonts on the dev page only). Routes `modA-*`, `modB-*`, `modA-android-*`. The
plugin's method is applied: value before asks (the welcome shows a short demo of Ava answering a call), one decision
per screen, optional steps skippable (website import, custom instructions), the plan following Structured's
"Subscribing" journey on UXKIN (a How it works timeline, then a Choose a plan sheet with Core, Nova, Apex, Monthly or
Yearly and Enterprise "Contact Zella Voice", Terms and Privacy under the button, no trial wording), alerts asked in the
checklist after a why screen and usable when denied, a celebration with toggles after approval, every state shown
(website loading, wrong code, card declined, ID unreadable, empty home) and Settings with Delete account. Checked at
390x844, 375x667 and 430x932 (local Playwright screenshots, not a device). Open for the owner on `sua-notes`: whether
Apple's in app purchase rule applies (Zella Voice is used outside the app, which may be exempt; if not, the payment
step opens the website) and what account deletion removes.

Update, later on 20 Dec 2026 (owner: "I never meant to update the colors, I meant modern UI, not colors"): the two
colour directions are dropped. The modern screens now use only the Zella Voice tokens (paper, midnight, coral, Geist),
light by default with a dark mode from the same tokens; recorded as D-328, which answers D-58. Routes are `mod-*`,
`mod-android-*` and `mod-dark-*`; the `modA` and `modB` routes are gone. Lesson: when the owner asks for "more modern",
change the interface, not the palette, unless they name colours.
