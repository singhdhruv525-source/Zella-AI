// The rules on Settings, Rules, in words (platform_settings keys with their labels and units). Pure: tested in
// web/tests/settingsKit.test.mjs.
// [key, label, help, unit]: unit "hour" is an hour of the day, shown as a US time
export const RULE_GROUPS = [
  ["Leads and tasks", "When work counts as late, for every business.", [
    ["response_time_minutes", "Reply to a new lead within", "Late replies show on reports and in alerts.", "minutes"],
    ["task_overdue_grace_minutes", "Grace before a task is overdue", "Extra time before a task counts as overdue.", "minutes"],
    ["task_escalate_hours", "Escalate overdue tasks after", "Overdue tasks then go to the business owner.", "hours"],
    ["team_summary_hour", "Daily team summary at", "In each business's own time.", "hour"],
  ]],
  ["Calls", "How calls are judged.", [
    ["missed_call_max_seconds", "A call counts as missed if shorter than", "These calls get a callback.", "seconds"],
    ["transfer_failure_threshold", "Flag a business after", "Failed transfers to a person in one day.", "transfers"],
    ["call_intel_monthly_limit", "AI call summaries per month", "Calls per business per month that the AI summarizes.", "calls"],
  ]],
  ["AI quality and knowledge", "When the AI receptionist's answers are checked.", [
    ["ai_low_confidence_questions", "Flag a call for review after", "Unsure answers in one call.", "answers"],
    ["knowledge_repeat_threshold", "Suggest new knowledge after", "Times the same question is asked.", "times"],
    ["response_sample_rate", "Quality review sample", "Share of AI conversations picked for a person to check: 0.1 is one in ten.", "of all"],
  ]],
  ["Onboarding and trials", "Reminders while a business is set up.", [
    ["invitation_reminder_hours", "Invitation reminders", "Hours after an owner invitation, for example 24, 72.", "hours"],
    ["setup_incomplete_after_days", "Flag an unfinished setup after", "Days after the business was created.", "days"],
    ["trial_notice_days", "Trial ending notices", "Days before a trial ends, for example 7, 3, 1.", "days"],
    ["draft_abandon_days", "A draft shows as abandoned after", "Days without any change. Nothing is deleted automatically.", "days"],
  ]],
];
// Settings the server reads with a default when no row exists yet: shown with that default; saving stores it.
export const UNSET_DEFAULTS = { draft_abandon_days: 30 };
export const asText = (v) => (typeof v === "string" ? v : Array.isArray(v) ? v.join(", ") : v === null || v === undefined ? "" : JSON.stringify(v));
// 0 to 23 as US times
export const hourLabel = (h) => { const n = Number(h); return `${n % 12 === 0 ? 12 : n % 12}:00 ${n < 12 ? "AM" : "PM"}`; };

