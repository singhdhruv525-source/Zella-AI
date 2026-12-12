// Plain words for internal codes that a screen could otherwise show (owner, 13 Dec 2026; UX-10, BRD-2). A code with no
// words here reads as a neutral sentence, never as the code itself.

// businesses.onboarding_status: every value its check constraint allows (STATUS_ORDER in wizardProgress.js plus the
// older plan, calendar, team and import stages, paused and failed): the furthest setup step that was saved.
const SETUP_STAGES = {
  started: "Just started",
  business_info: "Business details saved",
  owner_setup: "Owner saved",
  plan_setup: "Plan saved",
  calendar_setup: "Calendar saved",
  team_setup: "Team saved",
  customer_import: "Clients imported",
  industry_setup: "Hours and services saved",
  ai_setup: "AI receptionist saved",
  communications_setup: "Phone and messages saved",
  automation_setup: "Automations saved",
  testing: "Testing",
  ready: "Ready to go live",
  active: "Live",
  paused: "Paused",
  failed: "Setup failed",
};

export function setupStageWords(code) {
  if (code === null || code === undefined || code === "") return "Not started";
  return Object.prototype.hasOwnProperty.call(SETUP_STAGES, code) ? SETUP_STAGES[code] : "Setup in progress";
}
