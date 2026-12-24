// One "Go live readiness" list for a business's page (admin dashboard review, 30 Nov 2026), built from the server's two
// answers: the readiness ladder (zella_business_readiness) and the go live checklist (zella_activation_report). Nothing
// is decided here: every row shows what the server said. Where both answers check the same thing (the phone, the voice
// connection, the AI receptionist, the owner), the row is done only when both say so, and its detail is the one that
// isn't. Pure: tested in web/tests/businessGoLive.test.mjs.

// rows: [key, title, group, keys in the readiness ladder, keys in the go live checklist]
const ROWS = [
  ["owner", "Owner", "setup", ["owner"], ["owner"]],
  ["steps", "Setup steps", "setup", ["steps"], []],
  ["hours", "Opening hours", "setup", ["hours"], []],
  ["records", "Industry records", "setup", ["records"], []],
  ["capabilities", "Features switched on", "setup", ["capabilities"], []],
  ["identity", "Owner identity verified", "setup", [], ["identity"]],
  ["phone", "Phone line", "phone", ["phone"], ["phone"]],
  ["voice", "Voice connection", "phone", ["voice"], ["assistant"]],
  ["receptionist", "AI receptionist and its instructions", "phone", ["receptionist"], ["agent"]],
  ["transfer", "A way for callers to reach a person", "phone", [], ["transfer"]],
  ["fallback", "A fallback number a person answers", "phone", [], ["fallback"]],
  ["knowledge", "At least one approved answer", "phone", [], ["knowledge"]],
  ["automations", "At least one automation switched on", "calls", [], ["automations"]],
  ["test_call", "A test call passed", "calls", [], ["test_call"]],
  ["payment", "First payment", "calls", [], ["payment"]],
];

// A checklist answer. A check the server passed without the thing happening (not_needed, e.g. no payment while
// payments are off) keeps the server's words after the colon: "First payment: not needed until payments are live".
function fromList(c) {
  if (c.ok === true && c.not_needed === true) {
    const after = String(c.label ?? "").split(": ").slice(1).join(": ");
    return { ok: true, notNeeded: true, detail: after ? after[0].toUpperCase() + after.slice(1) : "Not needed" };
  }
  return { ok: c.ok === true, detail: c.ok === true ? "Done" : "Not yet" };
}

export const GROUPS = [
  ["setup", "Owner and setup"],
  ["phone", "Phone and AI receptionist"],
  ["calls", "Before taking calls"],
];

// readiness, activation: the server's reports ({ state, checks: [{ key, ok, detail }] } and
// { live, ready, checks: [{ key, ok, label }] }), either of which may be missing (not sent, not allowed, not available).
// Returns { rows: [{ key, title, group, ok, detail }], done, total, live, state } or null when neither report is there.
// A check the server sent that this list doesn't know is kept, in the last group, so nothing is hidden.
export function goLiveRows(readiness, activation) {
  const ladder = new Map((Array.isArray(readiness?.checks) ? readiness.checks : []).map((c) => [String(c.key), c]));
  const list = new Map((Array.isArray(activation?.checks) ? activation.checks : []).map((c) => [String(c.key), c]));
  if (!ladder.size && !list.size) return null;
  const used = { ladder: new Set(), list: new Set() };
  const rows = [];
  for (const [key, title, group, ladderKeys, listKeys] of ROWS) {
    const answers = [
      ...ladderKeys.filter((k) => ladder.has(k)).map((k) => { used.ladder.add(k); const c = ladder.get(k); return { ok: c.ok === true, detail: String(c.detail ?? "") }; }),
      ...listKeys.filter((k) => list.has(k)).map((k) => { used.list.add(k); return fromList(list.get(k)); }),
    ];
    if (!answers.length) continue;
    const ok = answers.every((a) => a.ok);
    const missing = answers.find((a) => !a.ok);
    const notNeeded = ok && answers.some((a) => a.notNeeded);
    const detail = ok ? (answers.find((a) => a.notNeeded)?.detail ?? answers.find((a) => a.detail && a.detail !== "Done")?.detail ?? "Done") : missing.detail || "Not yet";
    rows.push(notNeeded ? { key, title, group, ok, detail, notNeeded } : { key, title, group, ok, detail });
  }
  for (const [k, c] of ladder) if (!used.ladder.has(k) && k !== "live") rows.push({ key: k, title: String(c.detail ?? k), group: "calls", ok: c.ok === true, detail: c.ok === true ? "Done" : "Not yet" });
  for (const [k, c] of list) if (!used.list.has(k)) rows.push({ key: k, title: String(c.label ?? k), group: "calls", ok: c.ok === true, detail: c.ok === true ? "Done" : "Not yet" });
  const done = rows.filter((r) => r.ok).length;
  return { rows, done, total: rows.length, live: activation?.live === true || ladder.get("live")?.ok === true, state: typeof readiness?.state === "string" ? readiness.state : null };
}

// The panel's one-line summary: honest when a business is marked live but checks are still open.
export function goLiveSummary(g) {
  if (!g) return "";
  const open = g.total - g.done;
  if (g.live && open) return `Marked live, but ${open} ${open === 1 ? "check isn't" : "checks aren't"} done yet.`;
  if (g.live) return "Live, and every check is done.";
  if (!open) return "Everything needed to go live is in place.";
  return `${g.done} of ${g.total} done. These are left before this business can take calls.`;
}
