// Keep my account (zella_business_deletion_cancel, sql/zella_fallback_number_required.sql, D-273): the cancel never
// fails. When an old phone number conflict means the freeze can't be lifted, it answers kept_paused: true and the
// owner is told so; the database has already raised the admins' alert. Nothing more is promised (NN-11).
export const KEPT_PAUSED = "Your account is kept, but it stays paused until a phone number conflict is fixed. The Zella Voice team has been alerted.";

export function keptPausedNote(result) {
  return result?.kept_paused === true ? KEPT_PAUSED : null;
}
