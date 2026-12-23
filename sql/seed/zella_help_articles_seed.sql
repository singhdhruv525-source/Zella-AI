-- Zella Voice: the first published version of the help library (D-343, D-346), generated from docs/help by
-- web/scripts/build-help-library.mjs. Run after sql/zella_support_chat.sql, with the owner's approval of the words.
-- An article that already exists is left as it is (the admin dashboard's edits are never overwritten). Safe to run twice.
begin;
select public.zella_help_seed_article($h$what-zella-voice-does$h$, $h$product$h$, $h$everyone$h$, $h$What Zella Voice does$h$, $h$Zella Voice answers the phone for small businesses so no customer is missed. Ava, the AI receptionist, answers every
call, day and night, and everything she does lands in the business's own CRM: every customer, call, message, booking
and follow up in one place.

Zella Voice promises:
- Every call is answered, day and night.
- Ava only says what is true about the business, or honestly says "I'll have them call you".
- The business's data is its own and nobody else's.
- No spam, no wrong messages, no messages at 3 a.m.
- The business stays in control: nothing important happens without its rules.
- When something goes wrong, the business is told first.

Zella Voice works in the United States. Every plan includes Ava and the CRM.$h$, $h$PRODUCT.md §1 to §3$h$);
select public.zella_help_seed_article($h$ava-on-calls$h$, $h$ava$h$, $h$everyone$h$, $h$What Ava does on a call$h$, $h$- **Answers every call** with the business's greeting and tells callers she is an AI receptionist.
- **Answers questions** only from what the business taught her. If she doesn't know, she says so, takes a message, and
  the question shows up for the owner to answer next time.
- **Checks opening hours**, holidays and closures in the business's time zone.
- **Books, finds, moves and cancels real appointments** using the calendar, staff, rooms or equipment and the gaps
  between bookings. To change or cancel a booking, the caller gives the booking's confirmation code.
- **Recognizes returning callers** by the number they call from.
- **Takes messages** and logs what callers asked for, as callbacks and tasks for the team.
- **Handles emergencies** the business's way: the emergency steps are always on and the business is alerted at once.
- **Passes calls to a person** only to numbers the business approved, using the on call rota after hours. A failed
  transfer becomes a callback.
- **Never takes card or bank details.** A caller who starts to give them is stopped politely and offered a secure way.
- **Screens spam** before anything else happens.
- Ava can answer in English or Spanish, in one of the approved voices (Katie is the default).

The owner controls the greeting, the voice, when to transfer or take a message, things Ava must never say, after
hours behaviour and what she knows, in Settings, AI receptionist.$h$, $h$PRODUCT.md §7.1 and §7.2$h$);
select public.zella_help_seed_article($h$ava-texts-and-email$h$, $h$ava$h$, $h$everyone$h$, $h$Texts and email$h$, $h$- After a missed call, the business can send an automatic text ("Sorry we missed your call..."), within its rules
  and the customer's consent.
- Booking confirmations and reminders go by text and email, at sensible hours only.
- Customers can always reply STOP to stop texts, and reach a person.
- **Ava answering customers' texts** (two way AI texting) is coming later. When it opens, Ava answers with the same facts
  and rules as on calls, and hands upset, sensitive or complex texts to the team. It is included on Apex and an add on
  for Core and Nova.
- Texting from a business's own number needs the number registered with the US carriers first (see "Texting
  registration").$h$, $h$PRODUCT.md §7.1 (two way AI texting), §10$h$);
select public.zella_help_seed_article($h$the-crm$h$, $h$crm$h$, $h$everyone$h$, $h$The CRM$h$, $h$The CRM is where the business sees everything Ava and the team do. Its pages are shaped by the business's industry.

- **Today:** what needs doing now: calls needing attention, callbacks, today's bookings, follow ups and alerts.
- **Calendar:** day, week and staff views; book, move, cancel and confirm bookings; block time.
- **Inbox:** every conversation in one place, with notes, handover between staff and replies.
- **Calls:** every call with its outcome and summary. Transcripts are for managers and above.
- **Callbacks** and **Tasks and follow ups:** what the business owes, with who owns it and when it is due.
- **Leads** and **Customers:** one record per person with a timeline of every call, message, booking and note.
- **Knowledge base:** the answers Ava uses, with versions, and the questions callers asked that Ava couldn't answer.
- **Automations:** the follow ups the business switches on, within its rules.
- **Reports:** calls, bookings, response times, lead sources and usage.

Core businesses use the CRM in the Zella Voice app; Nova, Apex and Custom also get the web CRM on a computer.$h$, $h$PRODUCT.md §8.1 to §8.3$h$);
select public.zella_help_seed_article($h$plans-and-add-ons$h$, $h$plans$h$, $h$everyone$h$, $h$Plans and add ons$h$, $h$Every plan includes Ava, the AI receptionist, and the business's CRM. There is no free trial.

- **Core** runs in the Zella Voice app on a phone. Good for an owner who works mostly on the go.
- **Nova** adds the web CRM, so the team can see calls, customers and bookings on a computer too.
- **Apex** has the most included, for busier teams, including Ava answering customers' texts when that opens.
- **Enterprise and Custom** plans are for bigger businesses: choose "Contact Zella Voice" on the Plan step.

Each plan includes an amount of call minutes, texts, emails, team members, phone numbers and knowledge base words.
Add ons switch on extra features at the Plan step or later in Billing. Plans are paid monthly or yearly.

The assistant doesn't quote prices: the Plan step and Billing always show the current price, setup fee and what is
included. A plan can be changed later in Billing.$h$, $h$PRODUCT.md §2 (Plans), §13$h$);
select public.zella_help_seed_article($h$phone-numbers$h$, $h$phone$h$, $h$everyone$h$, $h$Phone numbers$h$, $h$A business either gets a **new local number** or **keeps its own number**:

- **New number:** pick the area code during setup. The number is chosen and bought when Zella Voice approves the
  business, never before.
- **Keep your number:** calls are forwarded from your current phone company to your Zella Voice number. The forwarding
  steps for your phone company come after approval, once the Zella Voice number exists. Only the last 4 digits of
  your number are shown on screen.
- **Moving your number to Zella Voice** (porting) comes later.

A business can add numbers and locations within its plan.$h$, $h$PRODUCT.md §8.10 (checklist, phone)$h$);
select public.zella_help_seed_article($h$texting-registration$h$, $h$phone$h$, $h$business$h$, $h$Texting registration$h$, $h$In the United States, phone carriers require a business to register before it texts customers from its own number.
Zella Voice walks the business through it after it goes live ("Finish setting up", texting registration): the
business's legal name, address and what it texts about. Until the carriers approve it, texts from that number wait.
Calls are answered the whole time.$h$, $h$PRODUCT.md §10$h$);
select public.zella_help_seed_article($h$integrations$h$, $h$integrations$h$, $h$everyone$h$, $h$Integrations$h$, $h$- **Calendars:** connect Google Calendar or Outlook so bookings and busy times stay in step.
- **Email from your own address:** a business can connect its Gmail or Outlook mailbox so emails to its customers come
  from its own address. Emails from Zella Voice to the business still come from Zella Voice.
- **Leads:** website forms and chat, Google Ads lead forms, and Facebook and Instagram leads.
- **Shopify:** order status for e-commerce callers.
- **Reviews:** Google reviews with reply drafts the owner approves.

Each integration is connected by the owner or an admin in Settings, Integrations, and can be disconnected at any time.
Some open later, as Zella Voice switches them on.$h$, $h$PRODUCT.md §8.6 (Integrations), §14$h$);
select public.zella_help_seed_article($h$billing$h$, $h$billing$h$, $h$everyone$h$, $h$Billing$h$, $h$- Plans renew automatically each month or year with the saved card. Receipts and invoices are in Billing.
- **A payment that fails:** the business is told and can pay from Billing. Until it is paid, some changes wait.
- **Refunds are never automatic.** A Zella Voice owner looks at every refund request personally. For a refund, a
  charge you don't recognize, or a double charge, the Zella Voice team helps straight away.
- **Changing plan:** in Billing; the new plan's price and what changes are shown before you confirm.
- **Cancelling:** the owner asks in Settings, Billing. Zella Voice confirms with the owner first.
- **Deleting the account:** the owner asks in Settings, Privacy, typing the business name. The account is frozen at once
  and deleted 30 days later, unless the owner changes their mind before then.
- Each plan includes minutes, texts and emails; Billing shows what has been used.$h$, $h$PRODUCT.md §13$h$);
select public.zella_help_seed_article($h$signing-up$h$, $h$signup$h$, $h$signup$h$, $h$Signing up$h$, $h$Signing up takes about 10 minutes. The steps:

1. **Account:** continue with Google, Apple or a code sent to your email. There is no password.
2. **Your calls:** agree to the Terms, the Privacy notice and how Ava handles your calls.
3. **Business:** your business name, industry, address and website.
4. **Teach Ava:** the questions callers ask most, with your answers (up to 3 now; more later).
5. **Receptionist:** pick Ava's voice and how she greets callers.
6. **Plan:** Core, Nova or Apex, monthly or yearly, and any add ons.
7. **Review:** one last look at everything.
8. **Payment:** your card is held, not charged (see "The card hold").
9. **Setup:** the seven Teach Ava cards, a photo ID, your phone number, notifications and a test call (recommended),
   then Submit.

Everything is saved as you go, so you can come back later. Unfinished signups get a reminder and are removed after 30
days. Healthcare, dental, legal, financial services, insurance and childcare businesses are set up by the Zella Voice
team for now: choose "Contact Zella Voice".

**Teach Ava** has seven cards: services and prices, hours, service area, common questions, emergencies, transfers, and
things Ava must never say. Write what is true for your business; Ava never makes answers up. For emergencies, write
what counts as one and what Ava should do, for example: "A burst pipe or no water: transfer the call to the owner's
cell, and take a message if no one answers." Everything can be changed any time after you go live.

**The photo ID** is a photo of the owner's ID. A person at Zella Voice checks it, and it is stored privately.

**After you submit,** Zella Voice reviews your business, usually within about 10 minutes, at any hour. A clean signup
may be approved automatically. If something needs a change, you'll see what to fix, fix it and submit again. Once
approved, your number is set up, Ava is created and your CRM opens.$h$, $h$PRODUCT.md §8.10$h$);
select public.zella_help_seed_article($h$card-hold$h$, $h$signup$h$, $h$signup$h$, $h$The card hold$h$, $h$At the Payment step your card is **held, not charged**. Your bank shows the amount as pending.

- The amount is the plan's first period, the setup fee and any add ons.
- It is charged only when Zella Voice approves your business.
- If Zella Voice can't approve it, the hold is released and you aren't charged.
- If nobody decides within 6 days, the hold is released automatically, you aren't charged, and you can pay again to
  continue. Everything you entered is kept. You get a reminder on day 4 if your checklist isn't finished.
- After approval, your plan renews from the next period, so the first period is never charged twice.
- Card details go only into the payment form on the Payment step. Never send a card number in chat.

Payment is by card, Apple Pay or Google Pay. Automatic payment for renewals is on by default and can be changed in
Billing.$h$, $h$PRODUCT.md §8.10$h$);
select public.zella_help_seed_article($h$privacy-and-recording$h$, $h$privacy$h$, $h$everyone$h$, $h$Privacy and recording$h$, $h$- A business's data is its own: no other business can see it, and Zella Voice staff see only what they need to help.
- Ava tells every caller she is an AI receptionist.
- **Call recording is off.** It can only be switched on once Zella Voice has approved the wording callers hear, and a
  caller who doesn't want to be recorded is offered a call back from a person.
- Customers can always stop messages (reply STOP) and reach a person.
- Zella Voice never asks for a password or a full card number in chat, email or on a call.
- The owner can export the business's data and ask for the account to be deleted.$h$, $h$PRODUCT.md §7.3 (recording), §16$h$);
select public.zella_help_seed_article($h$sign-in-and-security$h$, $h$account$h$, $h$everyone$h$, $h$Signing in and two step sign in$h$, $h$- Sign in with Google, Apple or a code sent to your email.
- **Two step sign in** (a code from an authenticator app) is optional for owners and recommended. Set it up in Settings,
  Security.
- If you think someone else used your account, tell the Zella Voice team straight away in this chat.$h$, $h$PRODUCT.md §8.7, D-337 public rule$h$);
select public.zella_help_seed_article($h$team-and-roles$h$, $h$account$h$, $h$business$h$, $h$Your team and their access$h$, $h$Owners and admins invite team members in Settings, Team access. Each person gets a role:

- **Owner:** everything, including billing, ownership transfer, deleting the account and exporting data.
- **Admin:** settings, the team, automations, integrations and the receptionist; not billing or ownership.
- **Manager:** daily work, money records, approvals, transcripts and reports.
- **Staff:** their assigned and team work: calls, callbacks, bookings, messages and records.
- **Viewer:** read only.

Removing someone takes away their access at once. The number of team members depends on the plan.$h$, $h$PRODUCT.md §8.6 (Team access), §8.7$h$);
select public.zella_help_seed_article($h$the-app$h$, $h$app$h$, $h$everyone$h$, $h$The Zella Voice app$h$, $h$The Zella Voice app is for every business, on iPhone and Android: calls and callbacks, the inbox, bookings, customers
and alerts in your pocket. Core businesses use the app; Nova, Apex and Custom can use the app and the web CRM. The app
is coming later; until then, the web works on a phone browser too.$h$, $h$PRODUCT.md §8.10 (the app), REQ-MOB public facts$h$);
select public.zella_help_seed_article($h$getting-help$h$, $h$support$h$, $h$everyone$h$, $h$Getting help$h$, $h$- **This chat:** the Zella Voice assistant answers questions about Zella Voice any time. When you ask for a person, or
  something needs our team, someone from the Zella Voice team joins, usually within 5 to 10 minutes.
- **Support requests:** businesses can also open a support request in Settings, Help and support, and follow the replies
  there.
- The assistant can explain and point you to the right step, but it can't change anything for you. The team can.
- The assistant only talks about your own account. It never shares anything about another business.$h$, $h$D-341 (the Help chat), PRODUCT.md §9 (Support)$h$);
commit;
