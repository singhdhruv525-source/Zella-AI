// What still blocks finishing Create Business, from the database (sql/zella_setup_finish_check.sql, owner, 16 Dec 2026,
// Review layout A): the Review step shows the list (setup_finish_check) and Finish refuses while it isn't empty
// (finishSetup asks first). Until the function is installed the answer says so (available false) and the finish keeps
// its own checks (owner_invite.ts), so nothing is let through that wasn't before.
import type { SupabaseClient } from "@supabase/supabase-js";

export const FINISH_CHECK_PERMISSIONS: Record<string, string> = { setup_finish_check: "businesses.view" };

// each blocker in words, in the order the database lists them; step: the wizard step that fixes it (null: none)
export const FINISH_WORDS: Record<string, string> = {
  NAME_MISSING: "Add the business name.",
  INDUSTRY_MISSING: "Choose the industry.",
  OWNER_MISSING: "Add the owner.",
  OWNER_INVITE_EXPIRED: "The owner's invitation link has expired. Choose Resend invitation on the business page.",
  NO_OPEN_DAYS: "Add opening hours for at least one day.",
  FALLBACK_NOT_SAVED: "Save the fallback number, a different line from the one that forwards to Zella Voice.",
  PLAN_NOT_SAVED: "Save the plan.",
  // the database refuses a cancelled or suspended business (NOT_ALLOWED): said as the one blocker (CodeAnt on #856)
  BUSINESS_NOT_ACTIVE: "This business is cancelled or suspended. Reactivate it on the business page before finishing setup.",
};
const STEPS = new Set(["business", "owner", "operations", "integrations", "plan"]);

export type FinishProblem = { code: string; step: string | null; text: string };
export type FinishCheck = { available: false } | { available: true; ready: boolean; problems: FinishProblem[] };

// The database's answer read strictly: an answer that isn't the expected shape is an error, never "ready"
export function readFinishCheck(data: unknown): FinishCheck {
  const d = data as { ready?: unknown; problems?: unknown } | null;
  if (!d || typeof d.ready !== "boolean" || !Array.isArray(d.problems)) throw new Error("The finish check's answer was incomplete.");
  const problems = d.problems.map((p) => {
    const code = String((p as { code?: unknown })?.code ?? "");
    const step = (p as { step?: unknown })?.step;
    return { code, step: typeof step === "string" && STEPS.has(step) ? step : null, text: FINISH_WORDS[code] ?? "Something required isn't saved yet." };
  });
  if (d.ready !== (problems.length === 0)) throw new Error("The finish check's answer didn't agree with itself.");
  return { available: true, ready: d.ready, problems };
}

export async function finishCheck(admin: SupabaseClient, businessId: string): Promise<FinishCheck> {
  const { data, error } = await admin.rpc("zella_setup_finish_problems", { p_business_id: businessId });
  if (error) {
    if ((error as { code?: string }).code === "PGRST202" || /Could not find the function/.test(String(error.message ?? ""))) return { available: false };
    // a cancelled or suspended business: a refusal Review shows in words, never a failed check to try again (CodeAnt on #856)
    if (String(error.message ?? "") === "NOT_ALLOWED") {
      return { available: true, ready: false, problems: [{ code: "BUSINESS_NOT_ACTIVE", step: null, text: FINISH_WORDS.BUSINESS_NOT_ACTIVE }] };
    }
    throw error;
  }
  return readFinishCheck(data);
}
