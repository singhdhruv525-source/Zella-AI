# Owner direction, 5 Dec 2026 (answer to the callback gap question), verbatim text pasted by the owner

For Zella Voice, each business is a tenant. Tenant isolation makes sure that one business cannot view or change another business’s calls, customers, appointments, messages, or other data.

This involves two related checks:
- Authentication: Who is making the request? Are they logged in or otherwise verified?
- Authorization: Does this user have permission to access this specific business and record?
Authentication alone is not enough. A user could be logged in but still try to access another business’s data. The backend must verify their business membership and permissions for each request.

With Supabase, Row Level Security (RLS) is one way to enforce this at the database level. Backend functions, storage, and automations also need appropriate checks, particularly when using privileged service credentials that bypass RLS.

You can describe the requirement to Claude like this:
Audit and enforce multi-tenant data isolation across Zella Voice. Verify that every request is appropriately authenticated and authorized, and that users can access only the businesses and records they have permission to use. Review Supabase RLS, backend functions, file storage, and automations, including any code that uses service-role credentials. Test whether a user from Business A can access or modify Business B’s data.

So every automation should aslo do that so they dont run on anoter buisness
Yes. Every Zella Voice automation needs tenant isolation too, so an event or action for Business A cannot use Business B’s data or run on its behalf.

For example, when Business A misses a call:
1. Zella Voice identifies which business owns the phone number and call.
2. It checks that the customer, phone number, message template, and settings belong to that same business.
3. The automation sends the follow-up using Business A’s approved configuration.
4. The activity is recorded under Business A.
The same principle applies to appointment reminders, callbacks, emails, reports, waitlists, and other automations. If the business cannot be verified, or the records belong to different businesses, the automation should stop and record an error for investigation.

Automations may run without a logged-in user, so they need their own trusted service identity and authorization checks. They should not simply trust a business ID supplied in a webhook or message; they must verify it against trusted records. This is especially important for n8n or backend processes using Supabase service-role credentials, because those credentials can bypass RLS.

You can add this to your instruction for Claude:
Audit and enforce tenant isolation across all Zella Voice automations, workflows, scheduled jobs, webhooks, and background tasks. Verify the business associated with every event using trusted records, and ensure every record read or changed and every external action belongs to that business. Reject mismatched or unverifiable business data, use the minimum permissions needed, and record failures for investigation. Test cross-business scenarios using the two test businesses, including workflows that use Supabase service-role credentials.

Architecture diagram
Here is a multi-tenant automation architecture for Zella Voice. It shows how each event is connected to the correct business before an automation can read data or take action.
Event occursCall, appointment, webhook,or scheduleReceive eventBackend or webhookVerify event sourceSignature or trusted serviceidentityIdentify businessUsing trusted recordsCheck automationpermissionsBusiness, event, andworkflowVerified and authorized?Stop and record errorRun automationWith verified businesscontextRead and updateThat business's recordsPerform actionCall, SMS, email, orappointmentRecord outcomeUnder the same businessNoYes
For example, if Business A misses a call, Zella Voice verifies which business owns the called number, finds that business’s missed-call settings, and checks the customer and message details against Business A before sending a follow-up.

The verified business context must travel with the event through the backend, n8n, and any queued jobs. Each component must enforce it when accessing data or sending a message. Supabase RLS provides a database safeguard where it applies; workflows using service-role credentials need explicit checks because those credentials can bypass RLS.

The diagram should  be related to every scenario
Yes, Dhruv. The architecture should cover every type of Zella Voice automation, not just missed calls. The central rule is:
Before an automation reads data or takes action, Zella Voice must establish which business it belongs to and verify that every related record and action belongs to that business.

The diagrams below describe the target architecture. They are not confirmation that your current code and n8n workflows already implement it.
1. Complete automation security architecture
5. Record and monitor4. Run the automation3. Establish business context2. Receive and verify1. Events that start automationRecord event, business,action, and outcomeStop safely, record failure,and alert when neededSend verified eventto workflow or jobBackend or n8n workflowRecheck ownership andsettingsbefore sensitive actionsPerform authorized actionFind business usingtrusted recordsCheck business status,permissions, and workflowsettingsVerify all related recordsbelong to that businessAll checks pass?Backend event receiverVerify sender, signature,user session, or serviceidentityCheck event identityand prevent duplicatesIncoming or missed callAppointment eventNew lead or callback requestIncoming SMS or emailScheduled taskBusiness user actionExternal service eventYesNoCheck fails
For user-triggered actions, the system verifies the user and their business permissions. For provider events and internal jobs, it verifies the sender or service identity. A business ID included in the incoming data is a clue to check—it is not proof that the event belongs to that business.
2. Scenarios this architecture must protect
Scenario	What starts it	What must be checked before it runs
Incoming call	A customer calls a business number	Verify the provider event and match the called number to the correct business. Load that business’s receptionist settings and knowledge.
Missed-call follow-up	A call is missed	Verify the call, business, destination number, follow-up settings, and whether a message has already been sent for that event.
Appointment booking	A caller or user books an appointment	Verify the business, customer, service, staff member or resource, availability, and appointment.
Appointment reschedule or cancellation	A caller or user changes an appointment	Verify the appointment belongs to the correct business and that the requester or workflow is authorized to change it.
Booking confirmation	An appointment is created	Verify the appointment and customer belong to the same business. Send using that business’s settings and correct contact details.
Appointment reminder	A reminder becomes due	Recheck that the appointment still belongs to the business and is still eligible—for example, it has not been cancelled.
Check-in flow	An appointment reaches the configured check-in stage	Check the appointment, customer, business settings, and current appointment status.
Waitlist	An opening becomes available	Match the opening and waitlist entry to the same business. Check the entry’s current status before contacting anyone.
Lead callback	A lead arrives or a callback is requested	Verify the lead’s source and business ownership, callback settings, destination, and authorization for the call.
Outbound call result	A callback is answered, missed, or fails	Match the provider result to the correct outbound call and business before updating the lead or starting the next step.
Retry or follow-up attempt	An earlier attempt is unanswered or fails	Recheck the business, lead or customer, current status, allowed attempts, and whether another attempt has already occurred.
Incoming SMS or email	A customer replies	Match the message and receiving number or account to the correct business and conversation before updating the inbox or triggering a workflow.
Outgoing SMS or email	A workflow needs to contact someone	Verify the customer, destination, business configuration, message content, permissions, and applicable messaging rules.
Knowledge update	A business changes its information	Verify the editor’s permissions and update only that business’s knowledge. Ensure the receptionist uses the correct business’s information.
Reports	A report is due or requested	Generate from the correct business’s data, respect its configured local time for scheduled reports, and send only to authorized recipients.
File or document processing	A business uploads a document	Verify the uploader and business ownership. Ensure the workflow and stored result remain restricted to that business.
Human handoff	A caller asks for a person or an escalation is needed	Use the correct business’s handoff settings and share only the information needed for that handoff.
Spam handling	A call or message is identified for spam handling	Apply the correct business’s rules and record the outcome under that business.
External integration or webhook	A provider or connected service sends an event	Verify the source, identify the connected business using trusted records, and validate every referenced record.
Business settings change	A user changes automation settings	Verify the user’s business membership and role. Future jobs should recheck the current settings before acting.
These are the scenarios the design should cover; each still needs to be checked against what Zella Voice actually supports and how its workflows are implemented.
3. Example: missed call → follow-up → callback attempts
Customer calls Business AProvider sends call eventVerify provider eventMatch called numberto Business ACheck missed-call statusand Business A's settingsFollow-up allowed?Send Business A's follow-upRecord message underBusiness ACallback requested or due?Verify lead, number,and callback settingsPlace authorized callbackCall outcomeAnswered: record outcomeNot answered: schedule retryif settings allowStop and record reasonYesNoYesNoAnsweredNot answered
Before each retry, the system should check again: Has the customer already been contacted? Has the business disabled the workflow? Has the lead’s status changed? Is this still Business A’s lead?
4. Example: appointment → confirmation → reminder → check-in
Appointment requestedVerify business, customer,service, and availabilityCreate appointmentSend confirmationSchedule reminderReminder becomes dueAppointment still eligible?Send reminderCheck-in event or scheduledcheckVerify current appointmentand business settingsRun check-in flowStop or update pendingactionYesNo
If an appointment is rescheduled or cancelled, the system needs to update or cancel the relevant pending reminders. A reminder job should also check the current appointment status when it runs.
5. How Zella Voice’s components fit together
Business dashboard or callerPhone, messaging,email, and other providersZella Voice backendVerification and authorizationSupabaseBusiness data and RLSEvent queue or scheduledjobsn8n workflowsCalls, messages,appointments, and reportsBusiness-scoped activityand operational logs
A useful design is for n8n to coordinate workflows while the backend provides controlled operations for sensitive data and actions. If n8n accesses Supabase directly with a service-role credential, it must explicitly enforce business ownership: that credential can bypass Row Level Security.

The most important test: use your two test businesses and attempt each scenario with mixed records—for example, Business A’s event with Business B’s customer or appointment. The action should be rejected, and the failure should be recorded.", 