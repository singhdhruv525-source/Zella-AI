// node --test web/src/receptionistProblem.test.mjs
// Owner decision 5 Dec 2026 (D-107): when the AI receptionist can't be served or synced, the business sees one plain
// apology, never the technical reason (it can quote AI model settings, D-96). The reason stays for Zella Voice admins.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { RECEPTIONIST_PROBLEM, RECEPTIONIST_UNCHECKED, editorProblem, problemNoticeClass, receptionistProblem, statusRetry } from "./receptionistProblem.js";

const TECHNICAL = "model setting missing: provider rejected the request";

const OK = { version: { sync_status: "live" }, last_problem: null, last_served_at: "2026-12-05T10:05:00Z" };

test("the status didn't load and the list's published version failed: the business sees the apology", () => {
  const versions = [
    { id: "2", status: "published", sync_status: "failed", sync_error: TECHNICAL },
    { id: "1", status: "superseded", sync_status: "live" },
  ];
  assert.equal(receptionistProblem(versions), RECEPTIONIST_PROBLEM);
  assert.equal(receptionistProblem(versions, null), RECEPTIONIST_PROBLEM);
});

test("the status loaded and the published version is live, waiting or not used yet: no apology", () => {
  for (const sync_status of ["live", "pending", "none"]) {
    assert.equal(receptionistProblem([{ id: "1", status: "published", sync_status }], { ...OK, version: { sync_status } }), null, sync_status);
  }
  assert.equal(receptionistProblem([{ id: "1", status: "superseded", sync_status: "failed" }], OK), null);
  assert.equal(receptionistProblem([], { version: null, last_problem: null, last_served_at: null }), null);
});

// CodeAnt nitpick on #291: with the status unread, an older failed published version the 20-row list leaves out (or a
// call that couldn't be served, which the list never shows) made the apology disappear. Now it is never silence.
test("the status didn't load and the list shows no failure: the \"couldn't check\" line, never nothing", () => {
  const draftsOnly = Array.from({ length: 20 }, (_, i) => ({ id: `d${i}`, status: "draft", sync_status: "none" }));
  assert.equal(receptionistProblem(draftsOnly, null), RECEPTIONIST_UNCHECKED);
  for (const sync_status of ["live", "pending", "none"]) {
    assert.equal(receptionistProblem([{ id: "1", status: "published", sync_status }]), RECEPTIONIST_UNCHECKED, sync_status);
  }
  assert.equal(receptionistProblem([{ id: "1", status: "superseded", sync_status: "failed" }]), RECEPTIONIST_UNCHECKED);
  assert.equal(receptionistProblem([]), RECEPTIONIST_UNCHECKED);
  assert.equal(receptionistProblem(undefined), RECEPTIONIST_UNCHECKED);
});

test("the \"couldn't check\" line is plain: no technical text, no exclamation mark, no claim of a problem", () => {
  assert.equal(RECEPTIONIST_UNCHECKED, "Couldn't check whether calls can use your receptionist. Try again.");
  assert.ok(!RECEPTIONIST_UNCHECKED.includes("!"));
  assert.ok(!RECEPTIONIST_UNCHECKED.includes(TECHNICAL));
});

// CodeAnt nitpick on #291: the list and the status are read separately, so the list can still show a failed version
// after the status saw its replacement go live. A status that loaded decides alone: no false apology.
test("a status that loaded decides: a failed version the list still shows never brings a false apology", () => {
  const stale = [{ id: "2", status: "published", sync_status: "failed" }, { id: "1", status: "superseded", sync_status: "live" }];
  assert.equal(receptionistProblem(stale, OK), null);
  assert.equal(receptionistProblem([{ id: "1", status: "published", sync_status: "live" }], { version: { sync_status: "failed" } }), RECEPTIONIST_PROBLEM);
});

test("the apology is plain: brand in full, no technical text, no exclamation mark (BRD-1, BRD-2)", () => {
  assert.equal(RECEPTIONIST_PROBLEM, "Sorry, Zella Voice has a technical issue with your receptionist. We're working to fix it as soon as possible.");
  assert.ok(!RECEPTIONIST_PROBLEM.includes("!"));
  assert.ok(!RECEPTIONIST_PROBLEM.includes(TECHNICAL));
});

test("business pages never ask for or show the technical reason (UX-3: the server doesn't send it either)", () => {
  for (const file of ["./BusinessReceptionist.jsx", "./BusinessSettings.jsx"]) {
    const src = readFileSync(new URL(file, import.meta.url), "utf8");
    assert.ok(!src.includes("sync_error"), `${file} reads sync_error`);
    assert.ok(!/last_problem|\.problems\b/.test(src), `${file} reads delivery problems`);
  }
});

// CodeAnt on #291: the status and the list pass through receptionistProblem.js too, so it is held to the same rule. Even if
// the server sent the reason again, whatever shape it came in, only the two fixed lines (or nothing) come out.
test("receptionistProblem.js answers only the two fixed lines, whatever reason it is handed", () => {
  const src = readFileSync(new URL("./receptionistProblem.js", import.meta.url), "utf8").replace(/\/\/.*$/gm, "");
  assert.doesNotMatch(src, /sync_error|\.problems\b|last_error|\.message\b|JSON\.stringify/);
  const at = "2026-12-05T10:00:00Z", allowed = new Set([RECEPTIONIST_PROBLEM, RECEPTIONIST_UNCHECKED, null]);
  const seen = new Set();
  for (const sync_status of ["failed", "live", "pending", TECHNICAL]) for (const reason of [TECHNICAL, [TECHNICAL], { message: TECHNICAL }])
    for (const last_served_at of [null, at, "2026-12-05T10:05:00Z", TECHNICAL]) for (const flags of [{}, { statusFailed: true }, { versionsFailed: true }, { statusFailed: true, versionsFailed: true }]) {
      const row = { status: "published", sync_status, sync_error: reason, problems: reason };
      const status = { version: row, last_problem: { at, problems: reason }, last_served_at, problems: reason };
      for (const said of [receptionistProblem([row], status), receptionistProblem([row]), editorProblem({ status, versions: [row], ...flags })]) {
        assert.ok(allowed.has(said), String(said));
        seen.add(said);
      }
    }
  assert.equal(seen.size, 3, "both lines and nothing were reached");
});

// CodeAnt (PR #291): the versions list holds only the 20 newest, and a call can fail (not_ready) with no version
// published, so the database's member-safe status (zella_assistant_delivery_status: the flag and when, never the
// reason) decides when it loads; the versions list is only the fallback.
test("the database's status shows the apology the versions list can't", () => {
  const draftsOnly = Array.from({ length: 20 }, (_, i) => ({ id: `d${i}`, status: "draft", sync_status: "none" }));
  // the failed published version is older than the 20 newest drafts
  assert.equal(receptionistProblem(draftsOnly, { version: { sync_status: "failed" } }), RECEPTIONIST_PROBLEM);
  // no version published, and a call couldn't be served, with none served since
  assert.equal(receptionistProblem([], { version: null, last_problem: { at: "2026-12-05T10:00:00Z", problems: null }, last_served_at: null }), RECEPTIONIST_PROBLEM);
  assert.equal(receptionistProblem([], { last_problem: { at: "2026-12-05T10:00:00Z" }, last_served_at: "2026-12-05T09:00:00Z" }), RECEPTIONIST_PROBLEM);
});
test("a call served after the last problem, or no problem at all: no apology from the status", () => {
  assert.equal(receptionistProblem([], { version: { sync_status: "live" }, last_problem: { at: "2026-12-05T10:00:00Z" }, last_served_at: "2026-12-05T10:05:00Z" }), null);
  assert.equal(receptionistProblem([], { version: { sync_status: "live" }, last_problem: null, last_served_at: "2026-12-05T10:05:00Z" }), null);
});
// CodeAnt nitpick on #291: the database sends microseconds, and Date.parse keeps only milliseconds, so a call served
// 1 to 999 microseconds after the problem compared equal and the apology stayed after the receptionist recovered.
test("a call served microseconds after the problem clears the apology; the same instant or earlier keeps it", () => {
  const at = "2026-12-05T10:00:00.123456+00:00";
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "2026-12-05T10:00:00.123457+00:00" }), null);
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "2026-12-05T10:00:00.1235+00:00" }), null);
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: at }), RECEPTIONIST_PROBLEM);
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "2026-12-05T10:00:00.123455+00:00" }), RECEPTIONIST_PROBLEM);
  // the same instant written in another offset compares equal; a later one in another offset is later
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "2026-12-05T11:00:00.123456+01:00" }), RECEPTIONIST_PROBLEM);
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "2026-12-05T11:00:00.123457+01:00" }), null);
  // whole seconds, and an unreadable served time (the problem stands)
  assert.equal(receptionistProblem([], { last_problem: { at: "2026-12-05T10:00:00Z" }, last_served_at: "2026-12-05T10:00:00.000001Z" }), null);
  assert.equal(receptionistProblem([], { last_problem: { at }, last_served_at: "not a time" }), RECEPTIONIST_PROBLEM);
  assert.equal(receptionistProblem([], { last_problem: { at: "not a time" }, last_served_at: null }), null);
});

// CodeAnt on #291: the versions list and the status are read separately, and a failed versions read stopped the editor
// before the status it had read could show. The editor's notice now comes from both reads, each on its own.
test("the versions list failed but the status loaded: the status still decides what shows", () => {
  const failed = { version: { sync_status: "failed" }, last_problem: null, last_served_at: null };
  assert.equal(editorProblem({ status: failed, versionsFailed: true }), RECEPTIONIST_PROBLEM);
  assert.equal(editorProblem({ status: OK, versionsFailed: true }), null);
  const unserved = { version: null, last_problem: { at: "2026-12-05T10:00:00Z" }, last_served_at: null };
  assert.equal(editorProblem({ status: unserved, versionsFailed: true }), RECEPTIONIST_PROBLEM);
  // while the versions list is still loading, a status that loaded decides too
  assert.equal(editorProblem({ status: failed }), RECEPTIONIST_PROBLEM);
});
test("the status failed: the versions list is the fallback; both failed, the \"couldn't check\" line", () => {
  const failedList = [{ id: "2", status: "published", sync_status: "failed" }];
  assert.equal(editorProblem({ statusFailed: true, versions: failedList }), RECEPTIONIST_PROBLEM);
  assert.equal(editorProblem({ statusFailed: true, versions: [{ id: "1", status: "published", sync_status: "live" }] }), RECEPTIONIST_UNCHECKED);
  assert.equal(editorProblem({ statusFailed: true, versionsFailed: true }), RECEPTIONIST_UNCHECKED);
});
test("nothing is said while a read it still needs is loading", () => {
  assert.equal(editorProblem({}), null);
  assert.equal(editorProblem({ versions: [{ id: "2", status: "published", sync_status: "failed" }] }), null);
  assert.equal(editorProblem({ statusFailed: true }), null);
});

// CodeAnt on #291: useLoad keeps the last data when a reload fails, so a status (or list) from an earlier success stays
// beside the failure. A read whose latest refresh failed is stale and never decides: an old "all fine" must not hide a
// problem that started since, and an old apology must not outlive its fix.
test("a status refresh that failed after an earlier success: the stale status never decides", () => {
  const okEarlier = { version: { sync_status: "live" }, last_problem: null, last_served_at: "2026-12-05T10:00:00Z" };
  const failedEarlier = { version: { sync_status: "failed" }, last_problem: null, last_served_at: null };
  const liveList = [{ id: "1", status: "published", sync_status: "live" }];
  assert.equal(editorProblem({ status: okEarlier, statusFailed: true, versions: liveList }), RECEPTIONIST_UNCHECKED);
  assert.equal(editorProblem({ status: failedEarlier, statusFailed: true, versions: liveList }), RECEPTIONIST_UNCHECKED);
  assert.equal(editorProblem({ status: okEarlier, statusFailed: true, versionsFailed: true }), RECEPTIONIST_UNCHECKED);
  // a fresh list that shows the published version failed is still the fallback
  const failedList = [{ id: "2", status: "published", sync_status: "failed" }];
  assert.equal(editorProblem({ status: okEarlier, statusFailed: true, versions: failedList }), RECEPTIONIST_PROBLEM);
});
test("both refreshes failed after earlier successes: neither stale read decides", () => {
  const failedList = [{ id: "2", status: "published", sync_status: "failed" }];
  const okEarlier = { version: { sync_status: "live" }, last_problem: null, last_served_at: "2026-12-05T10:00:00Z" };
  assert.equal(editorProblem({ status: okEarlier, statusFailed: true, versions: failedList, versionsFailed: true }), RECEPTIONIST_UNCHECKED);
  assert.equal(editorProblem({ statusFailed: true, versions: failedList, versionsFailed: true }), RECEPTIONIST_UNCHECKED);
});

// CodeAnt nitpick on #291: when the status read fails but the versions list loads, the notice says "Try again" with
// nothing to press (the page's error banner, which has the button, shows only when the versions read failed). The
// notice offers its own Try again whenever the status read failed and the page's banner doesn't already offer one.
test("a failed status read with the versions list loaded: the notice offers Try again", () => {
  assert.equal(statusRetry({ statusFailed: true, versionsFailed: false }), true);
  // the notice it goes with is the "couldn't check" line, or the apology from a list that shows a failed version
  assert.equal(editorProblem({ statusFailed: true, versions: [{ id: "1", status: "published", sync_status: "live" }] }), RECEPTIONIST_UNCHECKED);
});
test("no Try again of its own when the status loaded, or when the page's error banner already offers one", () => {
  assert.equal(statusRetry({ statusFailed: false, versionsFailed: false }), false);
  assert.equal(statusRetry({ statusFailed: false, versionsFailed: true }), false);
  assert.equal(statusRetry({ statusFailed: true, versionsFailed: true }), false);
  assert.equal(statusRetry({}), false);
});

// CodeAnt design nitpick on #291: the notice's Try again is a small button (32px), so on phones it gets the 44px tap
// minimum, as the call actions and the emergency check notice do
test("the notice's Try again is at least 44px tall on phones", () => {
  const jsx = readFileSync(new URL("./BusinessReceptionist.jsx", import.meta.url), "utf8");
  const css = readFileSync(new URL("./BusinessApp.css", import.meta.url), "utf8");
  assert.match(jsx, /<div className=\{problemNoticeClass\(text\)\} role="status">/);
  for (const text of [RECEPTIONIST_PROBLEM, RECEPTIONIST_UNCHECKED]) assert.match(problemNoticeClass(text), /\bba-problem-notice\b/);
  const phone = css.slice(css.indexOf("@media (max-width: 640px) {\n  .ba-call-head"));
  const block = phone.slice(0, phone.indexOf("\n}\n"));
  assert.match(block, /\.ba-problem-notice \.ba-btn\.sm \{ height: auto; min-height: var\(--zella-tap-min\); \}/);
});

// The apology says the receptionist has failed: the danger banner. "Couldn't check" keeps the warning look of the default
// banner (Impeccable Design Review nitpick on #291, BusinessReceptionist.jsx:222).
test("the notice is a danger banner for the apology and a warning banner for couldn't check", () => {
  assert.equal(problemNoticeClass(RECEPTIONIST_PROBLEM), "ba-banner error ba-problem-notice");
  assert.equal(problemNoticeClass(RECEPTIONIST_UNCHECKED), "ba-banner ba-problem-notice");
  const src = readFileSync(new URL("./BusinessReceptionist.jsx", import.meta.url), "utf8");
  assert.ok(src.includes("className={problemNoticeClass(text)}"), "ProblemNotice uses problemNoticeClass");
});
