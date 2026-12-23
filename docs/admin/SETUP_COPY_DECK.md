# Setup builder: copy deck

Words for the redesigned setup builder (admin screen 3, `web/src/CreateBusinessWizard.jsx` and `web/src/wizard/`).
The frontend lead uses these strings as written. They follow `ZELLA_VOICE_RULES.md` (BRD-1 to BRD-5, UX-2, UX-9 to
UX-11, NN-11) and `docs/ZELLA_COPY_CHANGELOG.md`. Pinned by `web/tests/setupContent.test.mjs`.

House rules in short: "Zella Voice" in full, sentence case, American English, no serial comma, no "&", no long dashes
or middle dots, no hyphenated compounds, no exclamation marks. A state word appears only when the server says it is
true: "Saved" after the save returns, "Passed" after the test call is recorded, "Live" after go live is recorded.

## Setup groups

Five groups, as the builder has them (`SETUP_GROUPS` in `web/src/wizard/groups.js`), over the twelve steps of
`WIZARD_STEPS` in their journey order (Locations shows only when the business can have more than one location). No field moves to a new place on the server.

| Group | Holds today's steps | One line help |
|---|---|---|
| Business | Business, Plan and pricing | Who the business is, and the plan that sets what every later step offers. |
| Owner | Owner and verification | Who runs the business and their documents. |
| Phone number | Phone and integrations (spam protection included) | How callers reach the AI receptionist and where calls go when it can't answer. |
| AI receptionist | AI receptionist, Hours and services, Team | What callers hear, when the business is open and who works there. |
| Before calls | Automations, Add ons, Locations, Review | What follows each call, the plan's add ons, other locations, then a last check and the owner's invitation. |

Test call (proposed, not built): a group to call the business's Zella Voice number and check the AI receptionist
answers as set up. Go live (proposed, not built): switching the business on from the builder. Their words below are
for when they are built; today's builder has neither.

Group headings in the side list use the group name alone. The page heading for a group is the name too, with the
one line help under it.

### Help for each part inside a group

| Part | Help |
|---|---|
| Business details | The basics Zella Voice uses across the CRM and the AI receptionist. |
| Opening hours | Used for bookings, for what the AI receptionist says about being open and for when follow ups go out. |
| Services | What the business offers. The AI receptionist describes only what is listed here. |
| Team | Optional. Without a team, bookings use the business's opening hours. |
| CRM words | Starts from the industry. Change a word only if the business says it differently. |
| Owner | The owner gets their own sign in to this business's workspace. The invitation goes out when you finish setup. |
| Verification documents | The business's registration and the owner's photo ID. Only Zella Voice admins can open them. |
| Plan | A billing admin reviews and saves the plan. The owner is invited only after it's saved. |
| Phone number | A new Zella Voice number, or the business's own number forwarded to Zella Voice. |
| Fallback number | Where calls go when the AI receptionist can't take them. Use a line a person answers. |
| Spam protection | On by default with safe settings. Zella Voice's platform rules always apply. |
| Greeting | The first thing callers hear. Say the business's name and that callers are speaking with its Zella Voice AI receptionist. |
| FAQs | Questions callers often ask, with the business's own answers. |
| Hand over to a person | When the AI receptionist transfers the call, and to whom. |
| Automations | They start only when the business goes live. Each one can be switched off. |
| Test call (proposed, not built) | Call the number below from any phone. Nothing is sent to customers during the test. |
| Review | Required items must be complete. Everything else can be finished later by you or the owner. |

### Greeting example

Shown as the placeholder in the greeting box, and as the default in the live preview when the box is empty:

> Thanks for calling Sunshine Dental Clinic. You're speaking with the Zella Voice AI receptionist. How can I help?

Never `I'm Zella` and never a greeting that hides that the caller is speaking with an AI (AI-7).

## Live preview

The panel beside the form that shows how the business will look and sound. Nothing in it is sent or called.

| Where | Words |
|---|---|
| Panel heading | Live preview |
| Note under the heading | Preview only. Nothing here is sent or called. |
| Card: how callers hear it | What callers hear |
| Card: the workspace | How the workspace looks |
| Row labels | Business name, Industry, Phone number, Hours today, Greeting, Voice, Transfers go to |
| A value that is empty | Not set yet |
| A value not saved yet | Not saved yet |
| Phone number before one is assigned | Assigned after setup |
| Hours on a closed day | Closed today |
| Voice list that didn't load | Voice list didn't load |
| Play button | Play greeting |
| Play button while it loads | Loading the voice… |
| Play that fails | The sample didn't play. Try again. |

## Progress

| Where | Words |
|---|---|
| Overall, some done | 3 of 13 done |
| Overall, none done | 0 of 13 done |
| Overall, all done | 13 of 13 done |
| Group state: nothing saved | Not started |
| Group state: some saved | In progress |
| Group state: all required saved | Done |
| Group state: only optional left | Done, optional items left |
| Group state: a required item is missing | Needs you |
| Group that is optional | Optional |
| Screen reader name for a group | Business: done. Owner: needs you. (group name, then its state) |
| Save button while saving | Saving… |
| After the save returns | Saved |
| Save that failed | Not saved. Try again. (Save not confirmed, when the answer never came back) |
| Unsaved changes on screen | Unsaved changes. Save them before you leave this group, or they're lost. |
| Test call waiting | Waiting for the call… |
| Test call recorded as answered | Passed |
| Test call not recorded | No call yet |
| Test call failed | Didn't answer. Check the phone number in Phone, then call again. |
| Live, before go live | Not live |
| Live, after go live is recorded | Live |

"Done" means saved and complete on the server, never "looked at". "Passed" means the server recorded the test call.
"Live" means go live is recorded, not that a call was answered.

## Buttons

| Where | Words |
|---|---|
| First save of a new business | Create draft and continue |
| Save and go to the next group | Save and continue |
| Save and leave | Save and exit |
| Finish when the owner isn't invited yet | Finish and send invitation |
| Finish when the owner is already invited | Save and finish |
| Start the test call | Start test call |
| Go live | Go live |
| Back | Back |
| Close the builder | Close |

## Errors

Every error says what happened, whether anything was saved and what to do next (UX-10).

| When | Words |
|---|---|
| A save failed | Not saved. Your changes are still here. (then the reason the server gave) |
| A save whose answer never came back | Save not confirmed. Your changes are still here. That didn't work, and it isn't clear whether anything was saved. Try again on this page without reloading it. (a reload starts a new creation key, so a retried first save could no longer find the business the first try made) |
| The duplicate check didn't run | Zella Voice couldn't check whether this business already exists. Nothing was saved. Check the businesses list yourself before you create it, or try again later. |
| A possible duplicate | This business may already be on Zella Voice. Nothing was saved. Check the businesses list before you create another one. If this is a different business, select Create anyway. |
| The plan didn't load | The plan didn't load. Nothing was changed. Try again. |
| The invitation wasn't sent | The owner's invitation wasn't sent, so the workspace isn't active yet. Everything you entered is saved. Fix the problem below, then select Try again. |
| A file type that can't be uploaded | This file type can't be uploaded. Nothing was saved. Upload a PDF, JPG, PNG, WEBP or HEIC file. |
| A file that is too large | This file is larger than 10 MB. Nothing was saved. Upload a smaller file. |

## Empty states

| Where | Words |
|---|---|
| No FAQs | No FAQs yet. Add the questions callers ask most, with the business's own answers. |
| No team | This step is optional. Without a team, bookings use the business's opening hours. |
| No services | No services added yet. The AI receptionist won't describe ones that aren't listed. (Use the business's own word for services.) |
| No modules for the industry | This industry has no modules yet. Add modules to the industry in Industry configuration, then return here. |
