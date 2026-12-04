import { ROLE_LABELS } from "../copy/adminRoles.js";

// Who is a Zella Voice owner on screen (owner decision D-80, 4 Dec 2026): the owner and the partner have exactly the
// same platform rights. The server says so in platform_owner (me_admin, admins_list), from the database's one rule;
// a screen reads that flag and never decides from the stored role. Anything but true is "not an owner" (fails closed).
// Hiding is not forbidding (UX-3): the server refuses every owner-only action to anyone else.
export const isPlatformOwner = (me) => me?.platform_owner === true;

// A never finished draft is deleted by either owner or a super admin (the database checks the same).
export const mayDeleteDraft = (me) => isPlatformOwner(me) || me?.role === "super_admin";

// The role label an admin is shown for themselves (sidebar card, avatar, settings): either Zella Voice owner reads
// "Zella Voice owner" by the server's flag, whatever their stored role; anyone else their role's label.
export function adminRoleLabel(me) {
  if (!me) return null;
  if (isPlatformOwner(me)) return ROLE_LABELS.zella_owner;
  return me.roleLabel ?? ROLE_LABELS[me.role] ?? me.role ?? null;
}
