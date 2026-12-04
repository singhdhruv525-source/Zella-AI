// Moving a number that belongs to another business, from the admin number dialogs (Settings > Phone number management,
// Voice & numbers > Numbers): zella_admin_number_assign refuses it (TRANSFER_REASON_REQUIRED) unless a transfer reason
// of 10 to 300 characters comes with it, sent as transferReason (docs/admin/MANAGE_BACKEND.md §1). These only decide
// when to ask for it; the database checks again. Pure: web/tests/numberTransfer.test.mjs.

const clean = (v) => String(v ?? "").replace(/[\s()-]/g, "");

// initial: the number as the dialog opened (id and businessId for an existing one); edit: as it is now; rows: the
// numbers this page knows ({ e164, business_id }); refused: the server already answered TRANSFER_REASON_REQUIRED.
export function transferNeeded(initial, edit, rows = [], refused = false) {
  if (refused) return true;
  if (!edit?.businessId) return false;
  if (initial?.id) return Boolean(initial.businessId) && edit.businessId !== initial.businessId;
  const e164 = clean(edit.e164);
  const owner = (rows ?? []).find((r) => r.e164 === e164);
  return Boolean(owner?.business_id) && owner.business_id !== edit.businessId;
}

// "" when the transfer reason can be sent, otherwise the words to show.
export function transferProblem(v) {
  const n = String(v ?? "").trim().length;
  return n >= 10 && n <= 300 ? "" : "Give a transfer reason of 10 to 300 characters. Moving the number sends the other business's calls here.";
}

// What number_assign receives: the dialog's fields and reason, plus, only for a transfer, transferReason and the business
// the page showed as the current owner (expectedBusinessId: the database refuses STALE if the number moved since; owner
// decision 4 Dec 2026).
export function assignFields(edit, reason, transferReason, needed, expected = null) {
  return needed ? { ...edit, reason, transferReason: String(transferReason ?? "").trim(), expectedBusinessId: expected } : { ...edit, reason };
}

// The business the page shows as the number's current owner: the row being reassigned, else the numbers this page
// listed, else what a lookup found (a row { business_id }); null when none is known.
export function expectedOwner(initial, edit, rows = [], looked = null) {
  if (initial?.id) return initial.businessId || null;
  const e164 = clean(edit?.e164);
  return (rows ?? []).find((r) => r.e164 === e164)?.business_id ?? looked?.business_id ?? null;
}
