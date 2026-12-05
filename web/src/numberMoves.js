// A move of the business's own number to another Zella Voice account, as the business sees it (M8 "Stop the move",
// owner decision D-93; sql/zella_number_moves.sql and sql/zella_business_number_moves.sql). The database decides who
// may stop it (owners and admins of the business the number moves FROM) and when (until Zella Voice completes it);
// these helpers only choose words. Nothing here says it stopped unless the server did.

export const canStopMove = (role) => role === "owner" || role === "admin";

export function moveStage(move, now = new Date()) {
  if (move?.status === "prepared") return { label: "Waiting for Zella Voice to approve", when: null };
  if (move?.status === "approved") {
    // the server's clock (on_hold) decides; the device's clock only when an older server doesn't say
    const held = typeof move.on_hold === "boolean" ? move.on_hold : Boolean(move.hold_until && new Date(move.hold_until) > now);
    return { label: held ? "Approved: on hold" : "Approved: can move at any time now", when: move.hold_until ?? null };
  }
  return { label: "Unknown", when: null };
}

// the answer of zella_business_number_move_stop: changed true means this request stopped it
export function stoppedMessage(result) {
  if (!result || typeof result.changed !== "boolean") throw new Error("Zella Voice didn't confirm the change. Refresh to see whether the move stopped.");
  return result.changed ? "Move stopped. The number stays with your business. Zella Voice will contact you." : "This move was already stopped. Nothing changed.";
}

const REFUSALS = [
  [/NOT_ALLOWED/, "Only an owner or admin of this business can stop a move of its number. Nothing changed."],
  [/NOT_STOPPABLE/, "This move was already completed or closed, so it can't be stopped here. Contact Zella Voice support. Nothing changed."],
  [/MFA_REQUIRED/, "Enter the code from your authenticator app first: sign out and sign in again. Nothing changed."],
  [/NOT_SIGNED_IN/, "Your session ended. Sign in again, then try again. Nothing changed."],
  [/NOT_FOUND/, "We couldn't find that move. Refresh the page. Nothing changed."],
];
export function stopError(error) {
  const raw = `${error?.code ?? ""} ${error?.message ?? error ?? ""}`;
  const hit = REFUSALS.find(([re]) => re.test(raw));
  return hit ? hit[1] : "We couldn't reach Zella Voice, so we don't know whether the move stopped. Refresh the page to check.";
}

// why the moves couldn't be shown: never shown as "no move"
export function moveLoadProblem(error) {
  const raw = `${error?.code ?? ""} ${error?.message ?? error ?? ""}`;
  if (/PGRST202|could not find the function/i.test(raw)) return { kind: "not_applied", text: "Number moves can't be shown yet: they need a Zella Voice database update." };
  if (/MFA_REQUIRED/.test(raw)) return { kind: "mfa", text: "Enter the code from your authenticator app to see number moves: sign out and sign in again." };
  return { kind: "error", text: "Number moves couldn't be loaded, so we can't say whether a number move is waiting." };
}
