// People tab rules mirrored from the server, for showing state only (the server decides). Pure:
// web/tests/businessPeople.test.mjs.
export const RESEND_COOLDOWN_MINUTES = 5;   // detail.ts RESEND_COOLDOWN_MINUTES

// When the owner's invitation can be sent again, or null when it can now.
export function resendAt(invitedAt, now) {
  if (!invitedAt) return null;
  const at = new Date(new Date(invitedAt).getTime() + RESEND_COOLDOWN_MINUTES * 60000);
  return at > now ? at : null;
}

// #169 rebuild R7 (D-115): the roles an admin may give a member here. Owners are made and changed only by ownership
// transfer, so an owner has no choices. The database checks it again (sql/zella_admin_member_role.sql).
export const ROLE_CHOICES = [["admin", "Admin"], ["manager", "Manager"], ["staff", "Staff"], ["viewer", "Viewer"]];
export const roleLabel = (role) => (role === "owner" ? "Owner" : ROLE_CHOICES.find(([v]) => v === role)?.[1] ?? String(role ?? ""));
export function roleChoices(member) {
  if (!member || member.role === "owner") return [];
  return ROLE_CHOICES.filter(([v]) => v !== member.role);
}
