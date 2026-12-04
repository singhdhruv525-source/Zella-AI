// Platform admin roles in the words admins read (one place, BRD-4). The server's list is settings.ts ROLE_LABELS.
export const ROLE_LABELS = {
  zella_owner: "Zella Voice owner", super_admin: "Super admin", platform_operations: "Platform operations",
  billing_admin: "Billing admin", support_admin: "Support admin", security_admin: "Security admin", read_only_admin: "Read only admin",
};
export const RESTRICTED = ["platform_operations", "billing_admin", "support_admin", "security_admin", "read_only_admin"];

// What a request for a second person would change, in words (admin/AccessRequests.jsx).
export function describeAccessRequest(r, catalog) {
  if (r.kind === "owner_role") return `Make ${r.target_email ?? "a former admin"} a Zella Voice owner`;
  const words = new Map((catalog ?? []).map(([k, t]) => [k, t]));
  const list = (r.permissions ?? []).map((p) => words.get(p) ?? p);
  return `${ROLE_LABELS[r.role] ?? r.role} may do: ${list.length ? list.join("; ") : "nothing"}`;
}
