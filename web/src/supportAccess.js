// Support access by Zella Voice, as the business sees it (M14 "End it now", owner decision D-93; sql/zella_support_access.sql
// and sql/zella_support_access_admin_end.sql). The database decides who may end a grant (owners and admins of the
// business that owns it); these helpers only choose words and order. Nothing here says it ended unless the server did.

export const canEndSupportAccess = (role) => role === "owner" || role === "admin";
// the workspace role can be stale after a membership change (CodeAnt nitpick on #274): once the server refuses this
// person (the close answered NOT_ALLOWED, or a refresh of the list did), End it now is no longer offered
export function mayEnd(role, { listError = "", closeRefused = false } = {}) {
  return canEndSupportAccess(role) && !closeRefused && listError !== loadProblem({ message: "NOT_ALLOWED" }).text;
}

// The server's state stands (CodeAnt, PR #274): this device's clock can be ahead of the database, so it never turns an
// open grant into an ended one or takes its End it now away. It only says when to ask the server again: one second after
// the next open grant should end, or every 30 seconds while the server still says open after that time. It can be
// behind the database too, so a wait read here is never longer than 30 seconds (CodeAnt nitpick on #274): an open
// grant the database has ended shows as ended within 30 seconds. null when nothing is open.
export const RECHECK_MS = 30_000;
export function nextCheckIn(rows, now = Date.now()) {
  if (!Array.isArray(rows)) return null;
  const ends = rows.filter((g) => g?.state === "open" && g.expires_at && !Number.isNaN(Date.parse(g.expires_at))).map((g) => Date.parse(g.expires_at) - now);
  if (!ends.length) return null;
  const next = Math.min(...ends);
  return next > 0 ? Math.min(next + 1000, RECHECK_MS) : RECHECK_MS;
}

// Coming back to the page (the tab visible again, or the window focused): ask the server again, so access ended
// elsewhere shows here (CodeAnt round 6 on #274). Never while hidden, and at most once per RETURN_GAP_MS, since one
// return fires both events.
export const RETURN_GAP_MS = 5_000;

// When the page asks the server again (CodeAnt design review on #274): access support opens while the page is open
// shows without a reload, so the page asks every minute while it is visible, even with no open grant (or before a first
// load succeeded), at the expiry check's pace while one is open, and never while the tab is hidden (coming back asks at
// once, refetchOnReturn). null: nothing scheduled
export const IDLE_CHECK_MS = 60_000;
export function checkIn(rows, visibility, now = Date.now()) {
  if (visibility === "hidden") return null;
  return nextCheckIn(rows, now) ?? IDLE_CHECK_MS;
}
export function refetchOnReturn(visibility, lastAt, now = Date.now()) {
  return visibility === "visible" && now - lastAt >= RETURN_GAP_MS;
}

const ORDER = { open: 0, expired: 1, closed: 1 };
export function sortGrants(rows) {
  if (!Array.isArray(rows)) return [];
  return [...rows].sort((a, b) => (ORDER[a.state] ?? 1) - (ORDER[b.state] ?? 1) || String(b.opened_at).localeCompare(String(a.opened_at)));
}

const LABELS = { open: "Open now", closed: "Ended", expired: "Ended by itself" };
export const stateLabel = (state) => LABELS[state] ?? "Unknown";

// the answer of zella_support_access_close: changed true means this request ended it. Only about that grant: support can
// open new access for an open ticket (the coordinator's words, 9 Dec 2026; design review on #274)
export function endedMessage(result, ticket) {
  if (!result || typeof result.changed !== "boolean") throw new Error("Zella Voice didn't confirm the change. Refresh to see whether support access ended.");
  return result.changed ? `Support access for ticket ${ticket} ended. Zella Voice support can no longer use it.` : "Support access had already ended. Nothing changed.";
}

const REFUSALS = [
  [/NOT_ALLOWED/, "Only an owner or admin of this business can end support access. Nothing changed."],
  [/MFA_REQUIRED/, "Enter the code from your authenticator app first: sign out and sign in again. Nothing changed."],
  [/NOT_SIGNED_IN/, "Your session ended. Sign in again, then try again. Nothing changed."],
  [/NOT_FOUND/, "We couldn't find that support access. Refresh the page. Nothing changed."],
];
export function supportAccessError(error) {
  const raw = `${error?.code ?? ""} ${error?.message ?? error ?? ""}`;
  const hit = REFUSALS.find(([re]) => re.test(raw));
  return hit ? hit[1] : "We couldn't reach Zella Voice, so we don't know whether support access ended. Refresh the page to check.";
}

// why the list couldn't be shown: never shown as "no access"
export function loadProblem(error) {
  const raw = `${error?.code ?? ""} ${error?.message ?? error ?? ""}`;
  if (/PGRST202|could not find the function/i.test(raw)) return { kind: "not_applied", text: "Support access can't be shown yet: it needs a Zella Voice database update." };
  if (/MFA_REQUIRED/.test(raw)) return { kind: "mfa", text: "Enter the code from your authenticator app to see support access: sign out and sign in again." };
  if (/NOT_ALLOWED/.test(raw)) return { kind: "not_allowed", text: "Only owners and admins can see support access." };
  return { kind: "error", text: "Support access couldn't be loaded, so we can't say whether support has access right now." };
}

// The server sends at most 51 open grants (sql/zella_support_access_admin_end.sql): the page shows the 50 newest and,
// when there are more, says so; ending one brings the next in (CodeAnt nitpick on #274)
export const OPEN_SHOWN = 50;
export function openShown(open) {
  const list = Array.isArray(open) ? open : [];
  const more = list.length > OPEN_SHOWN;
  return { shown: list.slice(0, OPEN_SHOWN), more, note: more ? `Showing the ${OPEN_SHOWN} newest open accesses. End one to see the next.` : "" };
}
// each End it now button is named for its ticket, starting with its visible words (WCAG 2.5.3)
export const endLabel = (ticket) => `End it now for ticket ${ticket}`;
