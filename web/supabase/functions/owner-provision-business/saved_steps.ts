// Which setup steps were saved, by step: businesses.setup_data.saved_steps = { <stepKey>: <ISO time> }.
// The setup wizard follows the journey order (owner decision, 1 Dec 2026: business, owner, integrations, receptionist,
// operations, team, automations, crm, plan, review), while onboarding_status stays the one way ladder in the older
// order that other screens and the go live rules read (advance() is unchanged). A step saved in the new order would
// otherwise look as if every step before it on the old ladder were saved too; this record says which step itself was
// saved. Tested in saved_steps_test.ts.
import type { SupabaseClient } from "@supabase/supabase-js";

type Json = Record<string, unknown>;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const obj = (v: unknown): Json => (v && typeof v === "object" && !Array.isArray(v) ? v as Json : {});

// each save action and the wizard step (web/src/wizardProgress.js WIZARD_STEPS) it belongs to
export const SAVED_STEP: Record<string, string> = {
  setup_save_business: "business",
  setup_save_owner: "owner",
  setup_save_operations: "operations",
  setup_save_team: "team",
  setup_save_receptionist: "receptionist",
  setup_save_integrations: "integrations",
  setup_save_spam: "integrations",
  setup_save_automations: "automations",
  // The CRM step is two saves, modules then terminology (CreateBusinessWizard.jsx). Only the second records "crm", so a
  // modules save whose terminology save then fails never reads as a saved step; setup_save_modules records none (the
  // business page's own modules save is not a wizard step either).
  setup_save_terminology: "crm",
};

// setup_data with the step's time merged into saved_steps; every other key and step is kept. Pure.
// before: the ladder (onboarding_status) before this save. When this is the first marker of a draft that was set up in
// the older order, it is kept as saved_steps_from, so what the ladder said was saved then stays saved
// (web/src/wizardProgress.js stepProgress); a draft begun in the journey order gets its first marker at "started" or
// none, so an early Phone save completes nothing else.
export function withSavedStep(setupData: unknown, step: string, at: string, before: string | null = null): Json {
  const data = obj(setupData);
  const steps = obj(data.saved_steps);
  const first = Object.keys(steps).length === 0 && typeof before === "string" && typeof data.saved_steps_from !== "string";
  return { ...data, ...(first ? { saved_steps_from: before } : {}), saved_steps: { ...steps, [step]: at } };
}

// A ladder read that failed. It is not a new draft: saving on would write the first marker without saved_steps_from,
// and an older draft's saved steps would read as not done. The function stops the save before it runs (index.ts).
export class LadderReadError extends Error {
  constructor() { super("The setup couldn't be read, so nothing was saved. Try again."); this.name = "LadderReadError"; }
}

// The ladder before a save, read only while the draft has no saved-step marker yet (else null: it isn't needed).
// No such business gives null (the save itself refuses it); a failed read throws LadderReadError.
export async function ladderBefore(admin: SupabaseClient, action: string, fields: Json): Promise<string | null> {
  if (!SAVED_STEP[action] || typeof fields.businessId !== "string" || !UUID.test(fields.businessId)) return null;
  let row: unknown;
  try {
    const answer = await admin.from("businesses").select("onboarding_status, setup_data").eq("id", fields.businessId).maybeSingle();
    if (answer.error) throw answer.error;
    row = answer.data;
  } catch (cause) {
    console.error("Setup ladder read failed", cause);
    throw new LadderReadError();
  }
  if (!row) return null;
  const data = obj((row as Json).setup_data);
  if (Object.keys(obj(data.saved_steps)).length > 0 || typeof data.saved_steps_from === "string") return null;
  const status = (row as Json).onboarding_status;
  return typeof status === "string" ? status : null;
}

const TRIES = 3;

export const STEP_NOT_RECORDED = "This step's changes went through, but it couldn't be marked as saved. Save again to finish.";
// A step whose marker couldn't be written. Its changes stand (and are audited); the save is answered as a failure, so
// the wizard never shows the step as saved without the marker the next load reads (PR #167, owner decision). Saving
// again repeats the step's writes (each save writes the same values) and records the marker.
export class StepNotRecordedError extends Error {
  constructor() { super(STEP_NOT_RECORDED); this.name = "StepNotRecordedError"; }
}

// Write one setup_data key from a fresh read, as a compare and set on updated_at: a write that landed in between (a
// step marker, another key) is read again and kept, never replaced by an earlier copy of the column. Throws when the
// row can't be read or kept changing.
export async function mergeSetupKey(admin: SupabaseClient, businessId: string, key: string, value: unknown): Promise<void> {
  for (let i = 0; i < TRIES; i++) {
    const { data: row, error } = await admin.from("businesses").select("setup_data, updated_at").eq("id", businessId).maybeSingle();
    if (error) throw error;
    if (!row) throw new Error("business not found");
    const { data: written, error: writeError } = await admin.from("businesses")
      .update({ setup_data: { ...obj((row as Json).setup_data), [key]: value }, updated_at: new Date().toISOString() })
      .eq("id", businessId).eq("updated_at", (row as Json).updated_at as string).select("id");
    if (writeError) throw writeError;
    if (Array.isArray(written) && written.length) return;
  }
  throw new Error(`setup_data.${key} could not be saved: the business kept changing`);
}

// After a save went through: record its step. The read and the write are one compare and set on updated_at, so a write
// that landed in between is read again and kept, never overwritten. Returns true once recorded, false for a save that
// has no step; a step that couldn't be recorded throws StepNotRecordedError (logged), and the function answers the save
// as a failure after auditing it.
export async function recordSavedStep(admin: SupabaseClient, action: string, fields: Json, result: unknown, at = new Date().toISOString(), before: string | null = null): Promise<boolean> {
  const step = SAVED_STEP[action];
  if (!step) return false;
  if (action === "setup_save_spam" && obj(result).saved === false) return false;   // not stored: spam isn't set up yet
  const given = typeof fields.businessId === "string" ? fields.businessId : obj(result).businessId;
  if (typeof given !== "string" || !UUID.test(given)) return false;
  try {
    for (let i = 0; i < TRIES; i++) {
      const { data: row, error } = await admin.from("businesses").select("setup_data, updated_at").eq("id", given).maybeSingle();
      if (error || !row) throw error ?? new Error("business not found");
      const seen = (row as Json).updated_at as string;
      const { data: written, error: writeError } = await admin.from("businesses")
        .update({ setup_data: withSavedStep((row as Json).setup_data, step, at, before), updated_at: new Date().toISOString() })
        .eq("id", given).eq("updated_at", seen).select("id");
      if (writeError) throw writeError;
      if (Array.isArray(written) && written.length) return true;
    }
    console.error(`Saved step ${step} could not be recorded: the business kept changing`);
  } catch (e) {
    console.error(`Saved step ${step} could not be recorded`, e);
  }
  throw new StepNotRecordedError();
}
