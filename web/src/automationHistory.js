// The Automations page's audit trail (zella_automation_history, D-363): what changed, when, and who. A change someone at
// Zella Voice or the system made comes back without a person and reads "Zella Voice".
const MISSING = new Set(["42P01", "PGRST205"]);
const fromTable = (a) => ({ id: a.id, automation_id: a.entity_id, action: a.action, at: a.created_at, user_id: a.user_id, by_zella: false, from: a.old_data?.status ?? null, to: a.new_data?.status ?? null });

// { rows, failed }. Until the update is applied the function is missing: then the table, as the page read it before
export async function loadAutomationHistory(client, businessId) {
  const { data, error } = await client.rpc("zella_automation_history", { p_business_id: businessId });
  if (!error) return { rows: Array.isArray(data) ? data : [], failed: !Array.isArray(data) };
  if (error.code !== "PGRST202") return { rows: [], failed: true };
  const t = await client.from("audit_logs").select("id, entity_id, action, created_at, user_id, old_data, new_data")
    .eq("business_id", businessId).eq("entity_type", "automation").order("created_at", { ascending: false }).limit(200);
  return t.error ? { rows: [], failed: !MISSING.has(t.error.code) } : { rows: (t.data ?? []).map(fromTable), failed: false };
}
export const changedBy = (a, nameOf) => (a.by_zella ? "Zella Voice" : nameOf[a.user_id] ?? "A team member");
export const statusChange = (a) => (a.to && a.from !== a.to ? `, ${a.from ?? "None"} to ${a.to}` : "");
