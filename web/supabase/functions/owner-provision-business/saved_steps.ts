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
  setup_save_modules: "crm",
  setup_save_terminology: "crm",
};

// setup_data with the step's time merged into saved_steps; every other key and step is kept. Pure.
export function withSavedStep(setupData: unknown, step: string, at: string): Json {
  const data = obj(setupData);
  return { ...data, saved_steps: { ...obj(data.saved_steps), [step]: at } };
}

const TRIES = 3;

// After a save went through: record its step. The read and the write are one compare and set on updated_at, so a write
// that landed in between is read again and kept, never overwritten. Returns whether a step was recorded. A failure is
// logged and never undoes the save itself (the wizard still counts the step saved in this session).
export async function recordSavedStep(admin: SupabaseClient, action: string, fields: Json, result: unknown, at = new Date().toISOString()): Promise<boolean> {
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
        .update({ setup_data: withSavedStep((row as Json).setup_data, step, at), updated_at: new Date().toISOString() })
        .eq("id", given).eq("updated_at", seen).select("id");
      if (writeError) throw writeError;
      if (Array.isArray(written) && written.length) return true;
    }
    console.error(`Saved step ${step} could not be recorded: the business kept changing`);
  } catch (e) {
    console.error(`Saved step ${step} could not be recorded`, e);
  }
  return false;
}
