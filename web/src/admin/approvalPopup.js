// Which request pops up for a Zella Voice owner (owner, 14 Dec 2026: "other owner should get the popup to approve").
// Reads the same waiting items as AI and phone, Today (zella_aiphone_today): the server says who may decide
// (can_decide: an owner or the partner, never the one who asked, AA1). Pure: tested in tests/approvalPopup.test.mjs.

// the kinds a second owner decides, each with its decide action on owner-provision-business
export const POPUP_KINDS = new Set(["number_order", "number_move", "switch_on"]);

// The oldest request this owner may decide that they haven't put off with Later in this sign in, or null.
export function nextApproval(items, later) {
  const skip = new Set(Array.isArray(later) ? later : []);
  const open = (Array.isArray(items) ? items : [])
    .filter((it) => it && typeof it.id === "string" && it.id && it.can_decide === true && POPUP_KINDS.has(it.kind) && !skip.has(it.id))
    .sort((a, b) => String(a.created_at ?? "").localeCompare(String(b.created_at ?? "")));
  return open[0] ?? null;
}
