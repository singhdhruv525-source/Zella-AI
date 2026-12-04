// When a business is live for its automations (BIZ-07), and what status a saved automation gets. Pure: live_test.ts.
//
// Live means setup finished and switched on by going live (onboarding_status "active"), not suspended, not cancelled.
// "is_active" alone is not enough: it is already true while a business is being tested after setup.
//
// The new rule starts real messages (turning an automation on for a live business starts it at once), so it is behind
// a switch the owner turns on with the deploy: the secret ZELLA_AUTOMATIONS_START_ON_SAVE = "on". Until then every
// save behaves exactly as before this change.
export const START_ON_SAVE_SWITCH = "ZELLA_AUTOMATIONS_START_ON_SAVE";
export const startOnSave = (value: string | undefined | null) => (value ?? "").trim().toLowerCase() === "on";

export type LiveBusiness = {
  onboarding_status?: string | null;
  is_active?: boolean | null;
  suspended_at?: string | null;
  cancelled_at?: string | null;
};

export function liveFor(b: LiveBusiness): boolean {
  return b.onboarding_status === "active" && !b.suspended_at && !b.cancelled_at;
}

// The status a save gives one automation is zella_setup_automation_status (sql/zella_setup_saves.sql); the edge function
// passes the switch in as start_on_save.
