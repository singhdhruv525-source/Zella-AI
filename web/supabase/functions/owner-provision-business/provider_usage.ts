// The Providers page's reads of Zella Voice's own records (web/src/admin/ProvidersPage.jsx). Read only, counts only:
// never a phone number, an email, a token or a business name.
//
//   provider_usage    (businesses.view) how many numbers, number orders, texting registrations, messaging profiles,
//                     calendars, Meta pages, Google Ads lead keys and Shopify stores there are, by status. A table that
//                     isn't installed yet reads { state: "not_installed" }; one that couldn't be read { state: "failed" },
//                     never 0 (UX-1).
//   provider_history  (audit.view) the latest changes for one service from audit_logs, by that service's own actions,
//                     with who made each. No two services share a pattern; one with no actions of its own reads
//                     { tracked: false }.

import type { SupabaseClient } from "@supabase/supabase-js";

type Json = Record<string, unknown>;
export type Count = { state: "ok"; counts: Record<string, number> } | { state: "too_many"; limit: number } | { state: "not_installed" } | { state: "failed" };

// PostgREST and Postgres codes for a table or column that doesn't exist yet
const MISSING = new Set(["42P01", "42703", "PGRST205", "PGRST204"]);
const ROWS = 10000;

async function tally(admin: SupabaseClient, table: string, columns: string, key: (r: Json) => string | null,
  filter?: (q: any) => any): Promise<Count> {
  let q: any = admin.from(table).select(columns);
  if (filter) q = filter(q);
  // one row more than counted: when it comes back the table has more than ROWS, said as too many, never counted as all
  const { data, error } = await q.limit(ROWS + 1);
  if (error) return MISSING.has(String((error as Json).code)) ? { state: "not_installed" } : { state: "failed" };
  if ((data ?? []).length > ROWS) return { state: "too_many", limit: ROWS };
  const counts: Record<string, number> = {};
  for (const r of (data ?? []) as Json[]) {
    const k = key(r);
    if (k) counts[k] = (counts[k] ?? 0) + 1;
  }
  return { state: "ok", counts };
}

const status = (r: Json) => (typeof r.status === "string" ? r.status : null);

export async function providerUsage(admin: SupabaseClient) {
  const [numbers, orders, registrations, messagingProfiles, calendars, meta, googleAds, stores] = await Promise.all([
    tally(admin, "business_phone_numbers", "status", status),
    tally(admin, "number_orders", "status", status),
    tally(admin, "texting_registrations", "status", status),
    tally(admin, "business_messaging_profiles", "status", status),
    tally(admin, "calendar_connections", "provider, status", (r) => (r.provider && r.status ? `${r.provider}:${r.status}` : null)),
    tally(admin, "meta_connections", "status", status),
    tally(admin, "google_lead_keys", "enabled", (r) => (r.enabled === true ? "enabled" : "off")),
    // Shopify stores are integrations rows of type store (sql/zella_store_orders.sql)
    tally(admin, "integrations", "status", status, (q) => q.eq("integration_type", "store")),
  ]);
  return { numbers, orders, registrations, messagingProfiles, calendars, meta, googleAds, stores, readAt: new Date().toISOString() };
}

// Each service's own audit actions (prefix patterns for LIKE). Services with none recorded yet have an empty list.
export const HISTORY_ACTIONS: Record<string, string[]> = {
  supabase: ["platform.setting_%", "platform.live_switch_%", "platform.maintenance_%", "platform.rollback_%"],
  telnyx: ["telephony.%", "texting.%"],
  vapi: ["platform.vapi_%", "calls.%", "provider_deletion.%"],
  deepgram: [],
  anthropic: ["platform.ai_model_%", "ai.%"],
  // no service has an action of its own below: a shared pattern (platform.voice_%, integrations.%) would show another
  // service's changes as this one's, so they read as not tracked (CodeAnt on #862)
  cartesia: [],
  elevenlabs: [],
  stripe: ["billing.%"],
  resend: ["business_email.%"],
  n8n: ["automation.%", "automations.%"],
  google: [],
  microsoft: [],
  "google-business": [],
  "google-ads": [],
  meta: [],
  shopify: [],
  persona: [],
};
export const HISTORY_PAGE = 15;

export async function providerHistory(admin: SupabaseClient, fields: Json) {
  const provider = typeof fields.provider === "string" ? fields.provider : "";
  const actions = HISTORY_ACTIONS[provider];
  if (!actions) throw new Error("Choose a service.");
  if (!actions.length) return { rows: [], tracked: false };
  const or = actions.map((a) => `action.like.${a}`).join(",");
  const { data, error } = await (admin.from("audit_logs").select("id, action, created_at, user_id, business_id") as any)
    .or(or).order("created_at", { ascending: false }).limit(HISTORY_PAGE);
  if (error) throw error;
  const rows = (data ?? []) as Json[];
  const ids = [...new Set(rows.map((r) => r.user_id).filter((x): x is string => typeof x === "string"))];
  const emails: Record<string, string | null> = {};
  await Promise.all(ids.map(async (id) => {
    const { data: u } = await admin.auth.admin.getUserById(id);
    emails[id] = u?.user?.email ?? null;
  }));
  return { tracked: true, rows: rows.map((r) => ({ id: r.id, action: r.action, created_at: r.created_at,
    actor: typeof r.user_id === "string" ? emails[r.user_id] ?? null : null, system: !r.user_id })) };
}
