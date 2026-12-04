// Who is a Zella Voice owner on screen (owner decision D-80, 4 Dec 2026): the owner and the partner have exactly the
// same platform rights. The server says so in platform_owner (me_admin, admins_list), from the database's one rule;
// a screen reads that flag and never decides from the stored role. Anything but true is "not an owner" (fails closed).
// Hiding is not forbidding (UX-3): the server refuses every owner-only action to anyone else.
export const isPlatformOwner = (me) => me?.platform_owner === true;

// A never finished draft is deleted by either owner or a super admin (the database checks the same).
export const mayDeleteDraft = (me) => isPlatformOwner(me) || me?.role === "super_admin";
