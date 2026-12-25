import { assert, assertEquals, assertMatch } from "jsr:@std/assert@1";
import { type Deps, type Json, notificationEmail, replyTo, runOnce, senderAddress } from "./logic.ts";
// @ts-ignore: plain JavaScript module shared with the web app
import { renderEmail } from "../_shared/businessEmails.js";

const note = (over: Json = {}): Json => ({
  notification_id: "n1", business_id: "b1", business_name: "Test Clinic", user_id: "u1", role: "owner", to: "owner@example.com",
  kind: "on_call_gap", severity: "warning", page_key: "on_call", title: "Gaps in this weekend's on call cover",
  body: "Nobody is on call from Saturday 18:00.", ...over,
});

function world(opts: { claimed?: Json[]; due?: Json[]; queueFails?: boolean; sendResult?: { ok: boolean; status: number; id?: string }; canSend?: boolean; from?: string | null; supportEmail?: string | null } = {}) {
  const calls: { fn: string; args: Json }[] = [];
  const sends: { body: Json; key: string }[] = [];
  const deps: Deps = {
    rpc: (fn, args) => {
      calls.push({ fn, args });
      if (fn === "zella_claim_notification_emails") return Promise.resolve({ data: opts.claimed ?? [], error: null });
      if (fn === "zella_queue_platform_email") return Promise.resolve(opts.queueFails ? { data: null, error: { message: "x" } } : { data: "e1", error: null });
      if (fn === "zella_claim_platform_emails") return Promise.resolve({ data: opts.due ?? [], error: null });
      return Promise.resolve({ data: "ok", error: null });
    },
    send: (body, key) => { sends.push({ body, key }); return Promise.resolve(opts.sendResult ?? { ok: true, status: 200, id: "re_1" }); },
    from: opts.from === undefined ? "Zella Voice <hello@example.com>" : opts.from,
    canSend: opts.canSend ?? true, appUrl: "https://app.example.com", supportEmail: opts.supportEmail ?? null,
  };
  return { deps, calls, sends };
}

Deno.test("a notification is written from the catalogue and queued once per person, then marked handed over", async () => {
  const w = world({ claimed: [note(), note({ user_id: "u2", to: "admin@example.com", role: "admin" })] });
  const st = await runOnce(w.deps);
  assertEquals(st.queued, 2);
  const q = w.calls.filter((c) => c.fn === "zella_queue_platform_email");
  assertEquals(q.map((c) => c.args.p_dedupe_key), ["email:N1:n1:u1", "email:N1:n1:u2"]);
  // the kind in neutral words; never the notification's own title or text (COM-5, PRV-3)
  assertEquals(q[0].args.p_subject, "Your on call cover has gaps");
  assertEquals(/Nobody is on call|Saturday 18:00|Gaps in this weekend/.test(String(q[0].args.p_text) + String(q[0].args.p_html)), false);
  // links open the business app: on_call notifications open the Team page, where the rota lives
  assertMatch(String(q[0].args.p_html), /https:\/\/app\.example\.com\/app\/team\?business=b1|https:\/\/app\.example\.com\/app\/team"/);
  assertEquals(w.calls.filter((c) => c.fn === "zella_finish_owner_email").map((c) => c.args.p_result), ["sent"]);
});

Deno.test("an emergency is written as N2: always sent, the time on the business's clock, a link to the call, no caller details", async () => {
  const B = "0b000000-0000-4000-8000-000000000001", CALL = "0c000000-0000-4000-8000-000000000001";
  const em = (over: Json = {}) => note({ business_id: B, kind: "emergency_call", severity: "urgent", page_key: "calls", title: "Emergency call",
    body: "Taylor Brooks: water through the ceiling", call_id: CALL, reported_at: "Dec 4, 2026 at 8:05 AM, Chicago time", email_code: "N2", ...over });
  const w = world({ claimed: [em(), em({ user_id: "u2", to: "admin@example.com", role: "admin" })] });
  const st = await runOnce(w.deps);
  assertEquals(st.queued, 2);
  const q = w.calls.filter((c) => c.fn === "zella_queue_platform_email");
  assertEquals(q.map((c) => [c.args.p_code, c.args.p_dedupe_key, c.args.p_mandatory]), [["N2", "email:N2:n1:u1", true], ["N2", "email:N2:n1:u2", true]]);
  assertEquals(q[0].args.p_subject, "Emergency reported on a call");
  assertMatch(String(q[0].args.p_text), /Emergency reported on a call at Dec 4, 2026 at 8:05 AM, Chicago time\. Open the CRM to see it\./);
  assertMatch(String(q[0].args.p_html), new RegExp(`https://app\\.example\\.com/app/calls\\?business=${B}&amp;call=${CALL}`));
  assertEquals(/Taylor|ceiling/.test(String(q[0].args.p_text) + String(q[0].args.p_html)), false);
  assertEquals(w.calls.filter((c) => c.fn === "zella_finish_owner_email").map((c) => c.args.p_result), ["sent"]);
});

Deno.test("an emergency without a call of its own still goes, linking to the calls list", () => {
  const m = notificationEmail(note({ business_id: "0b000000-0000-4000-8000-000000000001", kind: "emergency_call", severity: "urgent", call_id: null,
    reported_at: "Dec 4, 2026 at 8:05 AM, Chicago time", email_code: "N2" }), "https://app.example.com", null);
  assertEquals(m.code, "N2");
  assertMatch(m.html, /https:\/\/app\.example\.com\/app\/calls\?business=0b000000-0000-4000-8000-000000000001"/);
  // a call id that isn't a plain id is never put in the link
  const bad = notificationEmail(note({ business_id: "0b000000-0000-4000-8000-000000000001", kind: "emergency_call", severity: "urgent", call_id: "x&y",
    reported_at: "Dec 4, 2026 at 8:05 AM, Chicago time", email_code: "N2" }), "https://app.example.com", null);
  assertEquals(/x&amp;y|call=x/.test(bad.html), false);
});

Deno.test("an emergency email always goes out across versions: N1 unless the claim names N2 and gives its facts", async () => {
  const B = "0b000000-0000-4000-8000-000000000001";
  const legacy = note({ business_id: B, kind: "emergency_call", severity: "urgent", page_key: "calls", title: "Emergency call", body: "Taylor: flood" });
  const cases: [string, Json, string][] = [
    // this worker with the claim before sql/zella_emergency_alert_email.sql (worker deployed first, or the SQL rolled back)
    ["the claim before the migration", legacy, "N1"],
    // the claim names N1: an earlier worker already queued this person's copy as N1 (the cutover)
    ["the claim names N1", { ...legacy, email_code: "N1", call_id: null, reported_at: "Dec 4, 2026 at 8:05 AM, Chicago time" }, "N1"],
    // the claim names N2 but a fact is missing: never stopped, written as N1
    ["N2 without its time", { ...legacy, email_code: "N2", call_id: null }, "N1"],
    ["N2 with its facts", { ...legacy, email_code: "N2", call_id: null, reported_at: "Dec 4, 2026 at 8:05 AM, Chicago time" }, "N2"],
  ];
  for (const [why, item, code] of cases) {
    const w = world({ claimed: [item] });
    const st = await runOnce(w.deps);
    const q = w.calls.filter((c) => c.fn === "zella_queue_platform_email");
    assertEquals([st.queued, st.queueFailed], [1, 0], why);
    assertEquals([q[0].args.p_code, q[0].args.p_dedupe_key, q[0].args.p_mandatory], [code, `email:${code}:n1:u1`, true], why);
    assertEquals(/Taylor|flood/.test(String(q[0].args.p_text) + String(q[0].args.p_html)), false, why);
  }
});

Deno.test("a queue failure leaves the notification claimed for a retry", async () => {
  const w = world({ claimed: [note()], queueFails: true });
  const st = await runOnce(w.deps);
  assertEquals(st.queueFailed, 1);
  assertEquals(w.calls.filter((c) => c.fn === "zella_finish_owner_email").length, 0);
});

Deno.test("due outbox emails are sent with the business in the idempotency key and finished with their claim token", async () => {
  const due = [{ id: "e1", business_id: "b1", dedupe_key: "email:N1:n1:u1", to_email: "owner@example.com", cc: [], subject: "S", html: "<p>h</p>", text_body: "t", claim_token: "tok1" }];
  const w = world({ due });
  const st = await runOnce(w.deps);
  assertEquals(st.sent, 1);
  assertEquals(w.sends[0].key, "b1:email:N1:n1:u1");
  assertEquals(w.sends[0].body.to, ["owner@example.com"]);
  const fin = w.calls.find((c) => c.fn === "zella_finish_platform_email")!;
  assertEquals([fin.args.p_claim_token, fin.args.p_ok, fin.args.p_provider_id], ["tok1", true, "re_1"]);
});

Deno.test("a provider failure is recorded, never claimed as sent", async () => {
  const due = [{ id: "e1", business_id: "b1", dedupe_key: "k", to_email: "o@example.com", subject: "S", html: "h", text_body: "t", claim_token: "tok1" }];
  const w = world({ due, sendResult: { ok: false, status: 422 } });
  const st = await runOnce(w.deps);
  assertEquals(st.sendFailed, 1);
  const fin = w.calls.find((c) => c.fn === "zella_finish_platform_email")!;
  assertEquals([fin.args.p_ok, fin.args.p_error], [false, "HTTP 422"]);
});

Deno.test("without the provider key or a sender address nothing is claimed for sending", async () => {
  for (const o of [{ canSend: false }, { from: null }]) {
    const w = world({ ...o, due: [{ id: "e1" }] });
    const st = await runOnce(w.deps);
    assert(st.skippedSend);
    assertEquals(w.calls.some((c) => c.fn === "zella_claim_platform_emails"), false);
    assertEquals(w.sends.length, 0);
  }
});

Deno.test("strict: a notification is written from its kind only, never from its title or text, and never from sample values", () => {
  const m = notificationEmail({ business_name: "B", role: "owner", severity: "info" }, null, null);
  assertEquals(m.subject, "You have a new notification");
  const t = notificationEmail(note({ title: "New text from Taylor Brooks", body: "<b>Taylor</b>: my pain is worse", kind: "customer_reply" }), null, null);
  assertEquals(t.subject, "A new message is waiting for you");
  assertEquals(/Taylor|pain|&lt;b&gt;/.test(t.html + t.text + t.subject), false);
  assertEquals(/Harbor Hair Studio|support@example\.com/.test(t.html + t.text), false);
  let threw = "";
  try { notificationEmail({ business_name: "B", severity: "info" }, null, null); } catch (e) { threw = String(e); }
  assertMatch(threw, /MISSING_FIELD:N1:role/);
});

Deno.test("links open the right page in the business app", async () => {
  const pages: Record<string, string> = { calls: "/app/calls", "": "/app", home: "/app", appointments: "/app/calendar", on_call: "/app/team", "settings/billing": "/app/settings/billing" };
  for (const [key, path] of Object.entries(pages)) {
    const m = notificationEmail(note({ page_key: key || null, business_id: "0a1b2c3d-0000-4000-8000-000000000009" }), "https://app.example.com", null);
    assertMatch(m.html, new RegExp(`href="https://app\\.example\\.com${path.replace(/\//g, "\\/")}\\?business=0a1b2c3d-0000-4000-8000-000000000009"`), key);
  }
});

// ---- location and number emails (sql/zella_location_emails.sql), through the one intent queue and worker
// (sql/zella_email_intents_one_queue.sql, _shared/billingEmails.ts)
const intent = (over: Json = {}): Json => ({
  id: "i1", business_id: "b1", code: "P5", dedupe_key: "email:P5:loc1:1767225600",
  data: { business: "Test Acme Salons", location: "Uptown", changedBy: "Jordan", resumeDate: "15 Jan 2027 at 9:00 AM, Chicago time" },
  recipients: [{ key: "u1", user_id: "u1", email: "owner@example.com", role: "owner" }, { key: "u2", user_id: "u2", email: "admin@example.com", role: "admin" }], ...over,
});
function locWorld(intents: Json[]) {
  const w = world();
  const base = w.deps.rpc;
  w.deps.rpc = (fn, args) => fn === "zella_billing_email_claim" ? (w.calls.push({ fn, args }), Promise.resolve({ data: intents, error: null })) : base(fn, args);
  return w;
}

Deno.test("a location email is written from the catalogue once per person, keyed per event and person, with the location's own date", async () => {
  const w = locWorld([intent()]);
  const st = await runOnce(w.deps);
  assertEquals(st.intentsQueued, 1);
  const q = w.calls.filter((c) => c.fn === "zella_queue_platform_email");
  assertEquals(q.map((c) => c.args.p_dedupe_key), ["email:P5:loc1:1767225600:u1", "email:P5:loc1:1767225600:u2"]);
  assertEquals(q[0].args.p_subject, "Uptown is paused");
  assertMatch(String(q[0].args.p_text), /15 Jan 2027 at 9:00 AM, Chicago time/);
  assert(!/UTC|Z\b/.test(String(q[0].args.p_text)));
  assertEquals(w.calls.find((c) => c.fn === "zella_billing_email_done")!.args.p_status, "queued");
});

Deno.test("a missing fact holds the location email: no copy is queued for anyone", async () => {
  const w = locWorld([intent({ code: "P4", data: { business: "Test Acme Salons", location: "Uptown", hours: "Mon 9:00 AM to 5:00 PM", firstCall: "Now" } })]);
  const st = await runOnce(w.deps);
  assertEquals([st.intentsQueued, st.intentsHeld], [0, 1]);
  assertEquals(w.calls.filter((c) => c.fn === "zella_queue_platform_email").length, 0);
  const done = w.calls.find((c) => c.fn === "zella_billing_email_done")!;
  assertEquals(done.args.p_status, "held");
  assertMatch(String(done.args.p_error), /MISSING_FIELD:P4:phone/);
});

Deno.test("every location email in the catalogue renders strictly from its own facts", () => {
  const facts: Record<string, Json> = {
    P1: { location: "Uptown", locationAddress: "5 Oak Ave", nextStep: "connect its number" }, P2: { location: "Uptown", price: "$39.00 a month" },
    P3: { location: "Uptown" }, P4: { location: "Uptown", phone: "+15555550142", hours: "Mon 9:00 AM to 5:00 PM", firstCall: "Now" },
    P5: { location: "Uptown", changedBy: "Jordan" }, P6: { location: "Uptown", time: "4 Jan 2027 at 9:00 AM, Chicago time" },
    P7: { location: "Uptown", moved: 1, cancelled: 0 }, P8: { location: "Uptown", phone: "+15555550142", holdUntil: "1 Feb 2027 at 9:00 AM, Chicago time" },
    P9: { phone: "+15555550142", outcome: "released" }, P10: { newMain: "Uptown", oldMain: "Main", changedBy: "Jordan", time: "today" },
    P11: { location: "Uptown", phone: "+15555550155" }, P12: { location: "Uptown", phone: "+15555550142", time: "today" },
    P13: { phone: "+15555550142", direction: "out", time: "today" }, P14: { phone: "+15555550142", time: "today" }, P15: { changedBy: "Jordan", locations: "Uptown" },
    S7: { phone: "+15555550155" },
  };
  for (const [code, f] of Object.entries(facts)) {
    const m = renderEmail(code, { business: "Test Acme Salons", appUrl: "https://app.example.com", role: "owner", ...f } as never, { strict: true });
    assert(m.subject.length > 0 && !/!/.test(m.subject), code);
    assertMatch(m.text, /Zella\u00A0Voice/);
  }
});

// ---- the data deletion notice (M18, owner decision AA29, sql/zella_email_purge_notice.sql)
Deno.test("a purge notice is written strictly as M18, sent straight to the owner and finished, so the database erases the address", async () => {
  const w = world();
  const base = w.deps.rpc;
  w.deps.rpc = (fn, args) => fn === "zella_purge_notice_claim"
    ? (w.calls.push({ fn, args }), Promise.resolve({ data: [{ id: "p1", to_email: "owner@example.com", claim_token: "t1", data: { business: "Closed Salon", date: "Jan 21, 2027 at 9:00 AM, Chicago time" } }], error: null }))
    : base(fn, args);
  w.deps.legalAddress = "1 Example Street";
  const st = await runOnce(w.deps);
  assertEquals(st.purgeSent, 1);
  const s = w.sends.find((x) => x.key === "purge:p1")!;
  assertEquals(s.body.to, ["owner@example.com"]);
  assertEquals(s.body.subject, "Closed Salon's data is being deleted");
  assertMatch(String(s.body.text), /This is final/);
  assertMatch(String(s.body.text), /Zella Voice LLC, 1 Example Street\./);
  assertEquals(w.calls.find((c) => c.fn === "zella_purge_notice_finish")!.args, { p_id: "p1", p_claim_token: "t1", p_ok: true, p_provider_id: "re_1", p_error: null });
});

Deno.test("without a provider key or a sender, purge notices are not claimed: they wait, so no try is spent and none is given up", async () => {
  for (const o of [{ canSend: false }, { from: null }] as const) {
    const w = world(o);
    const base = w.deps.rpc;
    w.deps.rpc = (fn, args) => fn === "zella_purge_notice_claim"
      ? (w.calls.push({ fn, args }), Promise.resolve({ data: [{ id: "p2", to_email: "o@example.com", claim_token: "t2", data: { business: "B", date: "d" } }], error: null }))
      : base(fn, args);
    const st = await runOnce(w.deps);
    assertEquals(w.calls.some((c) => c.fn === "zella_purge_notice_claim"), false);
    assertEquals(w.calls.some((c) => c.fn === "zella_purge_notice_finish"), false);
    assertEquals(st.purgeFailed, undefined);
  }
});

Deno.test("a missing fact or a provider failure finishes the purge notice as a failure with a fixed code, never the provider's text", async () => {
  const cases = [
    [{ business: "B" }, null, "MISSING_FIELD:M18:date"],
    [{ business: "B", date: "d" }, { ok: false, status: 422, error: "Invalid to: o@example.com" }, "HTTP_422"],
    [{ business: "B", date: "d" }, { ok: false, status: 0, error: "connect failed for o@example.com" }, "SEND_FAILED"],
  ] as const;
  for (const [data, sent, code] of cases) {
    const w = world();
    const base = w.deps.rpc;
    w.deps.rpc = (fn, args) => fn === "zella_purge_notice_claim" ? Promise.resolve({ data: [{ id: "p2", to_email: "o@example.com", claim_token: "t2", data }], error: null }) : base(fn, args);
    if (sent) { const s0 = w.deps.send; w.deps.send = (b, k) => k === "purge:p2" ? Promise.resolve(sent) : s0(b, k); }
    const st = await runOnce(w.deps);
    assertEquals(st.purgeFailed, 1);
    const f = w.calls.find((c) => c.fn === "zella_purge_notice_finish")!.args;
    assertEquals(f.p_ok, false);
    assertEquals(f.p_error, code);
    assert(!String(f.p_error).includes("@"), "no address in the error");
  }
});

Deno.test("an intent that will be tried again is counted as failed in the run's statistics (review of #188)", async () => {
  const w = locWorld([intent()]);
  const base = w.deps.rpc;
  w.deps.rpc = (fn, args) => fn === "zella_queue_platform_email" ? (w.calls.push({ fn, args }), Promise.resolve({ data: null, error: { message: "down" } })) : base(fn, args);
  const st = await runOnce(w.deps);
  assertEquals([st.intentsQueued, st.intentsHeld, st.intentsFailed], [0, 0, 1]);
  assertEquals(w.calls.find((c) => c.fn === "zella_billing_email_done")!.args.p_status, "pending");
});

Deno.test("automatic emails come from Zella Voice with Reply-To support (architecture §14)", async () => {
  const due = [{ id: "e1", business_id: "b1", dedupe_key: "k", to_email: "o@example.com", subject: "S", html: "h", text_body: "t", claim_token: "tok1" }];
  const w = world({ due, from: "no-reply@example.com", supportEmail: "support@example.com" });
  await runOnce(w.deps);
  assertEquals(w.sends[0].body.from, "Zella Voice <no-reply@example.com>");
  assertEquals(w.sends[0].body.reply_to, "support@example.com");
});

Deno.test("a sender that already has a name is kept, and a missing or invalid support address adds no Reply-To", async () => {
  assertEquals(senderAddress("Zella Voice <no-reply@example.com>"), "Zella Voice <no-reply@example.com>");
  assertEquals(senderAddress(" no-reply@example.com "), "Zella Voice <no-reply@example.com>");
  assertEquals(replyTo(null), null);
  assertEquals(replyTo(""), null);
  assertEquals(replyTo("not an email"), null);
  assertEquals(replyTo("a@b.com\r\nBcc: x@y.com"), null);
  const due = [{ id: "e1", business_id: "b1", dedupe_key: "k", to_email: "o@example.com", subject: "S", html: "h", text_body: "t", claim_token: "tok1" }];
  const w = world({ due, from: "no-reply@example.com" });
  await runOnce(w.deps);
  assertEquals("reply_to" in w.sends[0].body, false);
});

// D-92 (owner, 4 Dec 2026), D-84: the export email (V6) is stored with a dead placeholder. The sender makes the
// link's code as it sends, gives the database only its SHA-256, puts the link in the email in memory, and never
// writes it back; without the app address, or when the database refuses the link, nothing is sent. The link works for
// 24 hours, more than once (D-368); the database decides that, not this sender.
const PLACEHOLDER = "https://export-link.zella-voice.invalid/";
const v6 = (over: Json = {}): Json => ({ id: "em1", business_id: "b1", code: "V6", dedupe_key: "email:V6:e5000000-0000-4000-8000-000000000001",
  to_email: "owner@example.com", subject: "Your data export is ready", html: `<a href="${PLACEHOLDER}">Download your export</a>`,
  text_body: `Download your export: ${PLACEHOLDER}`, claim_token: "c1", ...over });
const hex = async (s: string) => [...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)))].map((b) => b.toString(16).padStart(2, "0")).join("");

Deno.test("V6: the link is made at send time; the database gets only its hash; the email carries it, the outbox never", async () => {
  const w = world({ due: [v6()] });
  w.deps.linkSecret = "server-key";
  const rpc = w.deps.rpc;
  w.deps.rpc = (fn, args) => fn === "zella_export_link_mint"
    ? (w.calls.push({ fn, args }), Promise.resolve({ data: { job: "e5000000-0000-4000-8000-000000000001", business: "b1" }, error: null }))
    : rpc(fn, args);
  const st = await runOnce(w.deps);
  assertEquals(st.sent, 1);
  const mint = w.calls.filter((c) => c.fn === "zella_export_link_mint");
  assertEquals(mint.length, 1);
  assertEquals(mint[0].args.p_email, "em1");
  assertMatch(String(mint[0].args.p_hash), /^[0-9a-f]{64}$/);
  const html = String(w.sends[0].body.html), text = String(w.sends[0].body.text);
  // the code rides in the fragment (#...), which a browser never sends to the server: no access log or referrer holds it
  const link = /https:\/\/app\.example\.com\/export#j=e5000000-0000-4000-8000-000000000001&(amp;)?t=([0-9a-f]{64})/.exec(html);
  assert(link, html);
  assertEquals(link![1], "amp;", "the link's & is not escaped in the HTML");
  assert(text.includes(`#j=e5000000-0000-4000-8000-000000000001&t=${link![2]}`), "the plain text link is not the plain link");
  assert(!html.includes("/export?") && !text.includes("/export?"), "the code is in the query string");
  assertEquals(await hex(link![2]), mint[0].args.p_hash, "the link's code is not the one whose hash was stored");
  assert(text.includes(`t=${link![2]}`) && !html.includes(PLACEHOLDER) && !text.includes(PLACEHOLDER));
  // nothing written back holds the code: no call other than the send carries it
  assertEquals(w.calls.some((c) => JSON.stringify(c.args).includes(link![2])), false, "the code was written somewhere");
});

Deno.test("V6: no app address, or the database refuses the link: nothing is sent and the email fails with a fixed code", async () => {
  for (const [appUrl, refuse] of [[null, false], ["https://app.example.com", true]] as const) {
    const w = world({ due: [v6()] });
    w.deps.appUrl = appUrl;
    w.deps.linkSecret = "server-key";
    const rpc = w.deps.rpc;
    w.deps.rpc = (fn, args) => fn === "zella_export_link_mint"
      ? (w.calls.push({ fn, args }), Promise.resolve(refuse ? { data: null, error: { message: "NOT_READY" } } : { data: { job: "e5000000-0000-4000-8000-000000000001" }, error: null }))
      : rpc(fn, args);
    await runOnce(w.deps);
    assertEquals(w.sends.length, 0, `sent with appUrl ${appUrl}, refuse ${refuse}`);
    assertEquals(w.calls.filter((c) => c.fn === "zella_finish_platform_email").map((c) => [c.args.p_ok, c.args.p_error]), [[false, "EXPORT_LINK_UNAVAILABLE"]]);
  }
});

// CodeAnt on #269 (25 Dec 2026): the app address is a server setting, but it goes into the email's HTML. Every character
// of the link is escaped there, and an address that could end the attribute, or add a parameter or a second fragment,
// sends nothing.
Deno.test("V6: the whole link is escaped in the HTML, and an app address with a quote, bracket, &, ?, # or space sends nothing", async () => {
  const mintOk = (w: ReturnType<typeof world>) => {
    const rpc = w.deps.rpc;
    w.deps.rpc = (fn, args) => fn === "zella_export_link_mint"
      ? (w.calls.push({ fn, args }), Promise.resolve({ data: { job: "e5000000-0000-4000-8000-000000000001" }, error: null }))
      : rpc(fn, args);
  };
  for (const appUrl of ['https://app.example.com/"><script>x</script>', "https://app.example.com/?a=1&b=2", "https://app.example.com/a b",
    "https://app.example.com/#x", "https://app.example.com/'onmouseover='x", "https://app.example.com/<b>", "http://app.example.com", "https://",
    // a name before an @ is not the host: the browser would go to evil.example (CodeAnt on #269, thread 5055024400)
    "https://app.example.com@evil.example", "https://a:b@evil.example", "https://app.example.com/path@x", "https://app.example.com:8443@evil.example/"]) {
    const w = world({ due: [v6()] });
    w.deps.appUrl = appUrl; w.deps.linkSecret = "server-key"; mintOk(w);
    await runOnce(w.deps);
    assertEquals(w.sends.length, 0, `sent with the app address ${appUrl}`);
    assertEquals(w.calls.filter((c) => c.fn === "zella_export_link_mint").length, 0, `a link was made for the app address ${appUrl}`);
    assertEquals(w.calls.filter((c) => c.fn === "zella_finish_platform_email").map((c) => [c.args.p_ok, c.args.p_error]), [[false, "EXPORT_LINK_UNAVAILABLE"]]);
  }
  // a path and a trailing slash are fine, and every & of the link is escaped in the HTML, never in the plain text
  const w = world({ due: [v6()] });
  w.deps.appUrl = "https://app.example.com/crm/"; w.deps.linkSecret = "server-key"; mintOk(w);
  await runOnce(w.deps);
  const html = String(w.sends[0].body.html), text = String(w.sends[0].body.text);
  assertMatch(html, /href="https:\/\/app\.example\.com\/crm\/export#j=e5000000-0000-4000-8000-000000000001&amp;t=[0-9a-f]{64}"/);
  assert(!/&(?!amp;)/.test(html), "a raw & is left in the HTML");
  assertMatch(text, /https:\/\/app\.example\.com\/crm\/export#j=e5000000-0000-4000-8000-000000000001&t=[0-9a-f]{64}$/);
});

Deno.test("an email without the placeholder is sent as stored (no link is made)", async () => {
  const w = world({ due: [v6({ code: "N1", html: "<p>Hi</p>", text_body: "Hi" })] });
  await runOnce(w.deps);
  assertEquals([w.sends.length, w.calls.some((c) => c.fn === "zella_export_link_mint")], [1, false]);
});

// CodeAnt P2 (#269): the outbox tries an email again under the same provider key, which refuses a changed email, so a retry
// must carry the same link; another email, or another server key, gets another code
Deno.test("V6: a retry of the same email is the same email; another email or another key has another code", async () => {
  const send = async (id: string, secret: string | null) => {
    const w = world({ due: [v6({ id })] });
    w.deps.linkSecret = secret;
    const rpc = w.deps.rpc;
    w.deps.rpc = (fn, args) => fn === "zella_export_link_mint" ? Promise.resolve({ data: { job: "e5000000-0000-4000-8000-000000000001" }, error: null }) : rpc(fn, args);
    await runOnce(w.deps);
    return w.sends.map((x) => JSON.stringify(x));
  };
  const first = await send("em1", "server-key");
  assertEquals(first.length, 1);
  assertEquals(await send("em1", "server-key"), first);
  assert((await send("em2", "server-key"))[0] !== first[0]);
  assert((await send("em1", "other-key"))[0] !== first[0]);
  assertEquals(await send("em1", null), [], "sent with a code anyone could work out");
});
