// Platform admin roles in the words admins read (one place, BRD-4). The server's list is settings.ts ROLE_LABELS.
export const ROLE_LABELS = {
  zella_owner: "Zella Voice owner", super_admin: "Super admin", platform_operations: "Platform operations",
  billing_admin: "Billing admin", support_admin: "Support admin", security_admin: "Security admin", read_only_admin: "Read only admin",
};
export const RESTRICTED = ["platform_operations", "billing_admin", "support_admin", "security_admin", "read_only_admin"];

// What a request for a second person would change, in words (admin/AccessRequests.jsx).
export function describeAccessRequest(r, catalog) {
  if (r.kind === "owner_role") return `Make ${r.target_email ?? "a former admin"} a Zella Voice owner`;
  if (r.kind === "owner_change") return describeOwnerChange(r.target_email ?? "a former admin", r.role);
  const words = new Map((catalog ?? []).map(([k, t]) => [k, t]));
  const list = (r.permissions ?? []).map((p) => words.get(p) ?? p);
  return `${ROLE_LABELS[r.role] ?? r.role} may do: ${list.length ? list.join("; ") : "nothing"}`;
}

// D-80: removing or demoting either Zella Voice owner needs both owners. What one owner may ask about an owner (the
// other owner, or themselves), in words: the server's owner_change values (sql/zella_partner_equal_owner.sql).
export function describeOwnerChange(email, change, self = false) {
  if (self) {
    if (change === "deactivate") return "Step down as a Zella Voice owner and end your admin access";
    if (change === "clear_partner") return "Step down as a Zella Voice owner (you keep your admin role)";
    return `Change your role from Zella Voice owner to ${ROLE_LABELS[change] ?? change}`;
  }
  if (change === "deactivate") return `Remove ${email} as a Zella Voice owner and end their admin access`;
  if (change === "clear_partner") return `Remove ${email} as a Zella Voice owner (they keep their admin role)`;
  return `Change ${email} from Zella Voice owner to ${ROLE_LABELS[change] ?? change}`;
}

// The choices for one owner's row: `owner_role` is the zella_owner role account; the other owner (the partner) holds
// another role, so clearing the partner place is their way to stop being an owner. Another role only for the owner role.
export function ownerChangeChoices(admin) {
  if (admin?.platform_owner !== true) return [];
  const email = admin.email ?? "this owner", self = admin.isYou === true;
  const ownerRole = admin.role === "zella_owner";   /* owner_change shape: which choices exist; the server checks them (INVALID_OWNER_CHANGE) */
  const roles = ownerRole ? [...RESTRICTED, "super_admin"] : [];
  return [
    { value: "deactivate", label: describeOwnerChange(email, "deactivate", self) },
    ...(!ownerRole ? [{ value: "clear_partner", label: describeOwnerChange(email, "clear_partner", self) }] : []),
    ...roles.map((r) => ({ value: r, label: describeOwnerChange(email, r, self) })),
  ];
}
