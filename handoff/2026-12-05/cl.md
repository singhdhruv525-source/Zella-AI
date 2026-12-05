## 1 December 2026: setup builder content pass (branch `claude/setup-builder-content`)

Content review of every string in the admin setup wizard (`CreateBusinessWizard.jsx`, `wizard/*`). Words only: no
check, permission, layout or flow changed. 43 strings changed. Proposed on the branch; the owner's review of the pull
request approves them. Tests: `web/tests/setupContent.test.mjs`. Words for the redesigned builder:
`docs/admin/SETUP_COPY_DECK.md`.

| Where | Before | After | Rule |
|---|---|---|---|
| Finish, invitation not sent (CreateBusinessWizard.jsx) | The owner's invitation couldn't be sent, so the workspace was not activated. ... Fix the problem below and choose Try again. | The owner's invitation wasn't sent, so the workspace isn't active yet. Everything you entered is saved. Fix the problem below, then select Try again. | NN-11, UX-10 |
| Finish, existing account (CreateBusinessWizard.jsx) | The owner already has a Zella Voice account, so they were sent a sign in link instead. | ..., so the invitation is a sign in link. (Shown even when the email failed.) | NN-11 |
| Finish, invitation badge (CreateBusinessWizard.jsx) | Canceled meanwhile | Canceled | BRD-2 |
| Finish, receptionist note (CreateBusinessWizard.jsx) | until its phone number and voice provider are connected | until its phone number and voice connection are set up | BRD-4 |
| Review note (ReviewStep.jsx) | Finishing makes the workspace active ..., and emails the owner their invitation. | Finishing sends the owner their invitation email. Once it's sent, the workspace becomes active with its industry's modules and words. | NN-11, BIZ-5 |
| Duplicate check didn't run (CreateBusinessWizard.jsx) | We couldn't check whether this business is already on Zella Voice. / ... before making it, or try again later. | Zella Voice couldn't check whether this business already exists. / Nothing was saved. ... before you create it, or try again later. | UX-10 |
| Possible duplicate (CreateBusinessWizard.jsx) | Check the businesses list before making another one. If this is a different business, create it anyway. | Nothing was saved. Check the businesses list before you create another one. If this is a different business, select Create anyway. | UX-10 |
| Plan errors (CreateBusinessWizard.jsx, ReviewStep.jsx) | The plan couldn't be loaded: <reason>; Review and save the plan (Review changes), or discard the changes.; The saved plan couldn't be checked, so the owner can't be invited yet. | The plan didn't load. Nothing was changed. <reason>; The plan has unsaved changes. Select Review changes to save them, or discard them.; ... Nothing was changed. | UX-10 |
| Catch all error (wizard/api.js) | That didn't work. Check your connection and try again. | That didn't work. Reload the page to see what was saved, then try again. | UX-10 |
| Document upload (OwnerStep.jsx) | Upload a PDF, JPG, PNG, WEBP or HEIC file.; Files must be 10 MB or smaller. | This file type can't be uploaded. Nothing was saved. Upload a PDF, JPG, PNG, WEBP or HEIC file.; This file is larger than 10 MB. Nothing was saved. Upload a smaller file. | UX-10 |
| Invitation badge (OwnerStep.jsx) | Invitation: pending / revoked / cancelled (the stored value) | Invitation: Not sent yet, Sent, Accepted, Not sent, Canceled, Expired | BRD-4, BRD-3 |
| Greeting (ReceptionistStep.jsx) | The first thing callers hear. (no example) | The first thing callers hear. Say the business's name and that callers are speaking with its Zella Voice AI receptionist. Example: Thanks for calling Sunshine Dental Clinic. You're speaking with the Zella Voice AI receptionist. How can I help? | BRD-1, AI-7 |
| Placeholders (BusinessStep, OwnerStep, ReceptionistStep, TeamStep, OperationsStep) | e.g. ... | For example, ... | BRD-2 |
| Empty states (ReceptionistStep, TeamStep, ModulesStep) | No FAQs added yet.; You can skip this.; No modules are configured for this industry yet | No FAQs yet. Add the questions callers ask most, with the business's own answers.; This step is optional.; This industry has no modules yet | UX-11 |
| Words for the business, not the admin (OperationsStep, AutomationsStep) | when it says you're closed; These follow your ... records; Reach out when someone misses; Switched on for you, the usual ones for X | when it says the business is closed; These follow this business's ... records; Contact customers who miss their ... and offer to rebook.; The usual ones for X are switched on. | UX-9, BRD-2 |
| Phone and integrations (IntegrationsStep.jsx) | Phone setup (Telnyx); it is actually connected; Calendar & email; can trigger an automatic AI callback; 3 digits, optional | Phone setup; it's connected; Calendar and email; If New lead callback is on, the AI receptionist calls each lead that passes the consent checks.; Optional, 3 digits. | BRD-2, COM-14 |
| Business step (BusinessStep.jsx) | Changing the industry resets terminology and modules.; Locked after setup is finished.; Select industry | Changing the industry resets the CRM words and modules.; Can't be changed after setup is finished.; Select an industry | BRD-2 |
| Modules (ModulesStep.jsx) | turned on automatically | switched on automatically | BRD-4 |

Not changed, for the owner to decide:
- The step names "Owner & verification", "Hours & services", "Phone & integrations" and "Plan & pricing" live in
  `wizardProgress.js` and are repeated on the business page, Plans and Integrations screens. Changing "&" to "and"
  is one change across all of them, so it waits for the redesign's group names (copy deck).
- The industry greetings in `sql/zella_more_industries.sql` (9 industries) say "I'm Zella". They prefill the greeting
  box. Fixing them is a database change (new migration, DB-7) that needs the owner's approval.
- "The last invitation didn't go through. Finishing setup sends it again." is pinned by `businessesContent.test.mjs`;
  "tries again" would be more exact.

