// People tab rules mirrored from the server, for showing state only (the server decides). Pure:
// web/tests/businessPeople.test.mjs.
import { MEMBER_ROLES } from "../copy/labels.js";

export const RESEND_COOLDOWN_MINUTES = 5;   // detail.ts RESEND_COOLDOWN_MINUTES

// When the owner's invitation can be sent again, or null when it can now.
export function resendAt(invitedAt, now) {
  if (!invitedAt) return null;
  const at = new Date(new Date(invitedAt).getTime() + RESEND_COOLDOWN_MINUTES * 60000);
  return at > now ? at : null;
}

// #169 rebuild R7 (D-115): the roles an admin may give a member here. Owners are made and changed only by ownership
// transfer, so an owner has no choices. L2 (owner, 5 Dec 2026): at most Manager; only the business owner makes an Admin
// (REQ-LC-06), so Admin is never offered, and an Admin's role is changed only by them, down included. The database checks it again (sql/zella_admin_member_role.sql).
export const ROLE_CHOICES = MEMBER_ROLES.map((r) => [r.value, r.label]);
export const roleLabel = (role) => (role === "owner" ? "Owner" : ROLE_CHOICES.find(([v]) => v === role)?.[1] ?? String(role ?? ""));
export function roleChoices(member) {
  // only the business owner changes an Admin's role, down included (owner, 5 Dec 2026)
  if (!member || member.role === "owner" || member.role === "admin") return [];
  return ROLE_CHOICES.filter(([v]) => v !== member.role && v !== "admin");
}

// SEC-18: raising a role needs a second confirmation. The rulebook's ladder (TEN-9): viewer < staff < manager < admin.
// The edge function refuses a raise without it (owner-provision-business/detail.ts isRoleRaise), so this only decides
// when the pop-up shows the check box. Nothing chosen yet is not a raise.
const RANK = { viewer: 1, staff: 2, manager: 3, admin: 4 };
export function isRoleRaise(from, to) {
  if (!to) return false;
  return !(RANK[from] && RANK[to]) || RANK[to] > RANK[from];
}

// The page notice after the server confirmed (UX-2): whose role, and never "Role changed to ." when the answer has none
export function roleChangedNotice(name, role) {
  const who = name ? `${name}'s role` : "Their role";
  const label = role ? roleLabel(role) : "";
  return label ? `${who} changed to ${label}.` : `${who} changed.`;
}

// The database refuses to deactivate a business's last active owner (LAST_OWNER), so that row doesn't offer it
export function onlyActiveOwner(members, m) {
  if (!m || m.role !== "owner" || m.status !== "active") return false;
  return !(members ?? []).some((o) => o !== m && o.user_id !== m.user_id && o.role === "owner" && o.status === "active");
}
