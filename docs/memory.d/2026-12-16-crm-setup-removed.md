# CRM setup removed from Create Business (16 Dec 2026)

The owner asked whether CRM setup should exist, "bcz as soon as we choose the industry everything should work according
to that", and then: "just remove it for now". Checked first: a new business already gets every module of its industry
switched on when it is created (`zella_retry_provisioning`, the modules step), its work (bookings, check ins and so on)
starts from the industry (`zella_capabilities`) and is changed in the business's Settings, and its CRM words come from
the industry.

Done: the step is gone from the wizard (`web/src/wizardProgress.js`, `web/src/wizard/groups.js`, the save and Review
row in `CreateBusinessWizard.jsx` and `setupData.js`); a draft that would have reopened there (`automation_setup`) now
opens at Add ons; `CrmSetupStep.jsx`, `ModulesStep.jsx` and `TerminologyStep.jsx` were deleted (`TermTable.jsx` stays for
Industry configuration). A business page's Terminology card shows the words without an Edit button.

Open, for later (the owner said "for now"): the CRM words of one business can't be changed anywhere now (a Settings
page would be the place); the plan's CRM limits (contacts, custom fields) aren't shown yet; the module dependency rule
is still only in the edge function, and the words have no length rule in the database.

Lesson: `web/src/*.test.mjs` are tests too; run them with `node --test tests/*.mjs src/*.test.mjs`. Three of them had
gone stale since the plan moved to step 2 and step 3 was split; fixed here.
