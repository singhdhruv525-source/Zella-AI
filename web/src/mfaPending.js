// What to do with an admin's authenticator id waiting in this browser's list (mfa.js recordPendingMfaAdded), from the
// account's own authenticators (Supabase Auth listFactors().data.all):
//   "record": it is verified, so the server can confirm its audit entry (admin.mfa_added);
//   "drop":   it was never verified, or it is gone (setting up again removes unfinished ones). The server can never
//             confirm it (me_mfa_added answers 404), and nothing is lost: the database writes admin.mfa_added in the
//             same transaction that verifies an admin's authenticator (sql/zella_admin_sessions.sql);
//   "keep":   the list couldn't be read, so it is tried again later.
export function pendingFactorAction(factorId, factors) {
  if (!Array.isArray(factors)) return "keep";
  const factor = factors.find((f) => f && f.id === factorId);
  return factor && factor.status === "verified" ? "record" : "drop";
}
