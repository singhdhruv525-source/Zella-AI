// What the server recorded after an owner decides a waiting request, in words (UX-2): never more than its answer says.
// Shared by AI and phone, Today and the approval popup (ApprovalPopup.jsx).
import { ORDER_STATUS } from "../numberOrders.js";
import { viewerZone } from "../../lib/time";

export function resultText(card, approve, r) {
  if (!approve) return "Declined. Nothing was changed.";
  if (card.decide === "number_order_decide") {
    const s = r?.order?.status;
    return `Approved. The order is ${(ORDER_STATUS[s]?.[0] ?? "recorded").toLowerCase()}.`;
  }
  if (card.decide === "number_move_decide") return r?.hold_until ? `Approved. The move waits for its 24 hour hold, until ${new Date(r.hold_until).toLocaleString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", hour: "numeric", minute: "2-digit" })}.` : "Approved.";
  if (r?.status === "applied") return "Approved and switched on.";
  if (r?.waiting_for) return "Your approval is recorded. It stays off until the other Zella Voice owner approves.";
  return "Approved.";
}
