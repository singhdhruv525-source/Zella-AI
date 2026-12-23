import { readFileSync } from "node:fs";
import { test } from "node:test";
import assert from "node:assert/strict";
import { canEndSupportAccess, endedMessage, loadProblem, nextCheckIn, sortGrants, stateLabel, supportAccessError, openShown, endLabel } from "./supportAccess.js";

// M14 "End it now" (D-93): owners and admins end Zella Voice support access. The words must never say it ended unless
// the server said it changed, and a failed load must never read as "no access".
test("owners and admins may end support access; nobody else is offered the button", () => {
  assert.equal(canEndSupportAccess("owner"), true);
  assert.equal(canEndSupportAccess("admin"), true);
  for (const r of ["manager", "staff", "viewer", "", null, undefined, "superuser"]) assert.equal(canEndSupportAccess(r), false);
});
test("open grants come first, then the newest", () => {
  const rows = [
    { id: "a", state: "closed", opened_at: "2026-12-04T10:00:00Z" },
    { id: "b", state: "open", opened_at: "2026-12-03T10:00:00Z" },
    { id: "c", state: "expired", opened_at: "2026-12-05T10:00:00Z" },
    { id: "d", state: "open", opened_at: "2026-12-04T12:00:00Z" },
  ];
  assert.deepEqual(sortGrants(rows).map((r) => r.id), ["d", "b", "c", "a"]);
  assert.deepEqual(sortGrants(null), []);
});
test("every state has a word (UX-14); an unknown state is never shown as open", () => {
  assert.equal(stateLabel("open"), "Open now");
  assert.equal(stateLabel("closed"), "Ended");
  assert.equal(stateLabel("expired"), "Ended by itself");
  assert.equal(stateLabel("weird"), "Unknown");
});
test("success words follow what the server changed (UX-2, NN-11)", () => {
  // the coordinator's words, 9 Dec 2026 (design review on #274): only the grant that was ended; support can open new
  // access for an open ticket, so nothing may say it can't open anything at all
  assert.equal(endedMessage({ changed: true }, "T-42"), "Support access for ticket T-42 ended. Zella Voice support can no longer use it.");
  assert.equal(endedMessage({ changed: false }), "Support access had already ended. Nothing changed.");
  assert.throws(() => endedMessage(null));
  assert.throws(() => endedMessage({}));
});
test("refusals say what happened and that nothing changed (UX-10)", () => {
  assert.match(supportAccessError({ message: "NOT_ALLOWED" }), /owner or admin.*Nothing changed/);
  assert.match(supportAccessError({ message: "MFA_REQUIRED" }), /authenticator app.*Nothing changed/);
  assert.match(supportAccessError({ message: "NOT_FOUND" }), /couldn't find.*Nothing changed/);
  assert.match(supportAccessError({ message: "Failed to fetch" }), /couldn't reach Zella Voice.*don't know whether support access ended/i);
});
test("a failed load is never an empty list", () => {
  assert.equal(loadProblem({ code: "PGRST202", message: "Could not find the function public.zella_support_access_list" }).kind, "not_applied");
  assert.equal(loadProblem({ message: "MFA_REQUIRED" }).kind, "mfa");
  assert.equal(loadProblem({ message: "NOT_ALLOWED" }).kind, "not_allowed");
  assert.equal(loadProblem({ message: "Failed to fetch" }).kind, "error");
  for (const p of [loadProblem({ code: "PGRST202" }), loadProblem({ message: "MFA_REQUIRED" }), loadProblem({ message: "x" })]) assert.ok(p.text.length > 10);
});

// CodeAnt (PR #274, two rounds): the list is read once, so a grant that ends by itself while the page stays open must not
// keep saying "Open now" (UX-1); and the device clock never decides it, because it can be ahead of the database. The
// server's state stands: the page asks the server again when the next open grant should end, and again every 30
// seconds while the server still says open after that time.
test("the server's state stands; the page asks the server again when an open grant should end", () => {
  const now = Date.parse("2026-12-05T12:00:00Z");
  const rows = [
    { id: "a", state: "open", opened_at: "2026-12-05T09:59:00Z", expires_at: "2026-12-05T11:59:00Z" },
    { id: "b", state: "open", opened_at: "2026-12-05T11:00:00Z", expires_at: "2026-12-05T13:00:00Z" },
    { id: "c", state: "closed", opened_at: "2026-12-05T08:00:00Z", expires_at: "2026-12-05T10:00:00Z" },
  ];
  // a is past its end on this device's clock, but the server said open: it stays open, with End it now
  assert.deepEqual(sortGrants(rows).map((r) => `${r.id}:${r.state}`), ["b:open", "a:open", "c:closed"]);
  assert.equal(rows[0].state, "open", "the loaded rows are not changed");
  assert.equal(nextCheckIn(rows, now), 30_000, "past its end here but open on the server: ask again in 30 seconds");
  // CodeAnt nitpick on #274: this device's clock can be behind the database's too, so the wait to the end time read
  // here is never trusted for longer than 30 seconds: an open grant is asked about again at least every 30 seconds
  assert.equal(nextCheckIn([rows[1], rows[2]], now), 30_000, "an hour away here: asked again within 30 seconds all the same");
  assert.equal(nextCheckIn([{ id: "e", state: "open", opened_at: "2026-12-05T11:00:00Z", expires_at: new Date(now + 10_000).toISOString() }], now), 11_000,
    "one second after the next end time when that comes sooner");
  assert.equal(nextCheckIn([rows[2]], now), null, "nothing open: nothing to ask");
  assert.equal(nextCheckIn(null, now), null);
  assert.equal(nextCheckIn([{ id: "d", state: "open", opened_at: "2026-12-05T11:00:00Z", expires_at: null }], now), null);
});

// The action is a 44 px touch target (UX-19, D-82) whatever order the stylesheets load in: the shared .zs-btn rules
// (styles/components.css, settings/settings.css) set a smaller min-height with one class, so the 44 px rule needs two
// (CodeAnt nitpick, PR #275).
test("the zs-access-action button keeps its 44 px height over the shared button rules", () => {
  const css = readFileSync(new URL("./settings/settings.css", import.meta.url), "utf8");
  assert.match(css, /\.zs-btn\.zs-access-action\s*\{[^}]*min-height:\s*44px/);
});

// A failed refresh keeps the last rows (useAsync), so the expiry check is armed again when the refresh fails, not only
// when the rows change: a short network error doesn't stop the page asking the server (CodeAnt, PR #274).
test("the expiry check is armed again after a failed refresh", () => {
  const src = readFileSync(new URL("./settings/SupportAccessPanel.jsx", import.meta.url), "utf8");
  const effect = src.match(/const wait = checkIn\(data, visibility\);[\s\S]*?\}, \[([^\]]*)\]\);/);
  assert.ok(effect, "the expiry check effect is there");
  // and when the tab's visibility changes (the minute check stops while hidden; CodeAnt design review on #274)
  assert.deepEqual(effect[1].split(",").map((s) => s.trim()).sort(), ["data", "error", "reload", "visibility"]);
});

// CodeAnt round 6 on #274 (SupportAccessPanel.jsx:35): access ended elsewhere (another owner, another tab, the support
// side) shows here when the person comes back to the page: it asks the server again when the tab becomes visible or the
// window gets focus, at most once every few seconds (both events fire on one return), never while hidden
test("the list is asked for again when the person comes back to the page, cheaply", async () => {
  const { refetchOnReturn, RETURN_GAP_MS } = await import("./supportAccess.js");
  assert.equal(RETURN_GAP_MS, 5_000);
  assert.equal(refetchOnReturn("visible", 0, 10_000), true);
  assert.equal(refetchOnReturn("visible", 10_000, 12_000), false);   // the focus right after the visibility change
  assert.equal(refetchOnReturn("visible", 10_000, 15_000), true);
  assert.equal(refetchOnReturn("hidden", 0, 10_000), false);
  const src = readFileSync(new URL("./settings/SupportAccessPanel.jsx", import.meta.url), "utf8");
  for (const ev of ['document.addEventListener("visibilitychange", back)', 'window.addEventListener("focus", back)',
    'document.removeEventListener("visibilitychange", back)', 'window.removeEventListener("focus", back)']) assert.ok(src.includes(ev), ev);
  assert.match(src, /if \(!refetchOnReturn\(document\.visibilityState, lastAsk\.current, now\)\) return;/);
});

// CodeAnt round 6 on #274 (SupportAccessPanel.jsx:90): the confirm's Cancel and End it now are 44 px targets on a phone
// (UX-19, --zella-tap-min), over the shared .zs-btn height (two classes)
test("the confirm's buttons are 44 px targets on a phone", () => {
  const css = readFileSync(new URL("./settings/settings.css", import.meta.url), "utf8");
  assert.match(css, /@media \(max-width: 760px\) \{ \.zs-dialog-foot > \.zs-btn \{ min-height: var\(--zella-tap-min\); \} \}/);
});

// design review on #274 (SupportAccessPanel.jsx:59, :111), the coordinator's words of 9 Dec 2026: a failed refresh keeps
// the last rows and their End it now, under a banner that says they may be out of date; the confirm speaks only of the
// grant being ended
test("a failed refresh keeps the last rows, marked as possibly out of date; the confirm is about this grant only", () => {
  const src = readFileSync(new URL("./settings/SupportAccessPanel.jsx", import.meta.url), "utf8");
  assert.match(src, /We couldn't refresh support access\. This shows what we last loaded, which may be out of date\./);
  assert.match(src, /state\.error && !state\.data \?/, "the plain error only when nothing was loaded");
  assert.match(src, /From now on, Zella Voice support can no longer use this access for ticket \{ending\.ticket\}\. A page they were already loading may still finish\. Your ticket stays open\. If support needs access again, it will show here and the owners will get an email\./);
  assert.doesNotMatch(src, /can't open anything in your account/);
  assert.match(src, /endedMessage\(data, ending\.ticket\)/);
});

// CodeAnt nitpicks on #274: the server sends at most 51 open grants; the page shows 50 and says there are more, and each
// End it now button is named for its ticket, so a screen reader tells them apart
test("the page shows the first 50 open grants and says when there are more", () => {
  const open = Array.from({ length: 51 }, (_, i) => ({ id: String(i), state: "open" }));
  const r = openShown(open);
  assert.equal(r.shown.length, 50); assert.equal(r.more, true);
  assert.match(r.note, /^Showing the 50 newest open accesses\. End one to see the next\.$/);
  const few = openShown(open.slice(0, 3));
  assert.equal(few.shown.length, 3); assert.equal(few.more, false); assert.equal(few.note, "");
});
test("each End it now button is named for its ticket, starting with its visible words", () => {
  assert.equal(endLabel("ZV 1A2B3C4D"), "End it now for ticket ZV 1A2B3C4D");
  const panel = readFileSync(new URL("./settings/SupportAccessPanel.jsx", import.meta.url), "utf8");
  assert.match(panel, /aria-label=\{endLabel\(g\.ticket\)\}/);
  assert.match(panel, /openShown\(open\)/);
});

// CodeAnt design review on #274 (SupportAccessPanel.jsx:34, Major): access support opens while the page is open shows
// without a reload: the page asks the server again every minute even with no open grant, at the expiry check's pace
// while one is open, and not at all while the tab is hidden (coming back asks at once)
test("the page keeps asking while it is visible, even with no open grant, and stops while hidden", async () => {
  const { checkIn, IDLE_CHECK_MS, RECHECK_MS } = await import("./supportAccess.js");
  const now = Date.parse("2026-12-09T10:00:00Z");
  assert.equal(IDLE_CHECK_MS, 60_000);
  assert.equal(checkIn([], "visible", now), IDLE_CHECK_MS, "no grant at all");
  assert.equal(checkIn([{ state: "closed" }], "visible", now), IDLE_CHECK_MS, "only ended grants");
  assert.equal(checkIn(null, "visible", now), IDLE_CHECK_MS, "not loaded (a failed first load is asked again too)");
  assert.equal(checkIn([{ state: "open", expires_at: "2026-12-09T12:00:00Z" }], "visible", now), RECHECK_MS, "open: the expiry check's pace");
  assert.equal(checkIn([{ state: "open", expires_at: "2026-12-09T12:00:00Z" }], "hidden", now), null);
  assert.equal(checkIn([], "hidden", now), null);
  const panel = readFileSync(new URL("./settings/SupportAccessPanel.jsx", import.meta.url), "utf8");
  assert.match(panel, /checkIn\(data, visibility\)/, "the panel schedules with checkIn and the tab's visibility");
  assert.doesNotMatch(panel, /const wait = nextCheckIn\(data\)/);
});

// CodeAnt nitpick on #274 (SupportAccessPanel.jsx:27): the workspace role can be stale after a membership change. When the
// server refuses (the close answers NOT_ALLOWED, or a refresh of the list does), End it now is no longer offered
test("End it now goes once the server says this person may no longer end or see support access", async () => {
  const { mayEnd, loadProblem } = await import("./supportAccess.js");
  const refused = loadProblem({ message: "NOT_ALLOWED" }).text;
  assert.equal(mayEnd("admin", {}), true);
  assert.equal(mayEnd("viewer", {}), false);
  assert.equal(mayEnd("admin", { closeRefused: true }), false);
  assert.equal(mayEnd("owner", { listError: refused }), false);
  assert.equal(mayEnd("owner", { listError: "Support access couldn't be loaded, so we can't say whether support has access right now." }), true, "another failure keeps the action");
  const panel = readFileSync(new URL("./settings/SupportAccessPanel.jsx", import.meta.url), "utf8");
  assert.match(panel, /mayEnd\(w\.role, \{ listError: state\.error, closeRefused \}\)/);
});
