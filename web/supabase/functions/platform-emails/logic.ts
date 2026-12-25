// platform-emails: the one path for emails from Zella Voice to businesses. Pure logic (no network of its own), tested
// in logic_test.ts. One run:
//   1. notifications that go by email (zella_claim_notification_emails) are written from the shared catalogue
//      (email N1, or N2 for an emergency; strict: a missing fact stops that email) and queued in the outbox
//      (zella_queue_platform_email), keyed email:<code>:<notification>:<person>, so a retry never queues twice
//   1b. every email intent (zella_billing_email_claim: billing codes A to I, location and number codes P and S7) is
//      written by the one shared worker (_shared/billingEmails.ts), strict, one copy per person, keyed
//      email:<code>:<object>:<person>; a missing fact holds the intent
//   2. due outbox emails (zella_claim_platform_emails) are sent through Resend with Idempotency-Key
//      <business>:<key>, and finished with the claim token they came with (zella_finish_platform_email)
// While email_live is off the database hands out nothing to send (rows become test mode). Without a sender address or
// the provider key, step 2 is skipped and nothing is claimed.
// @ts-ignore: plain JavaScript module shared with the web app
import { EXPORT_LINK_PLACEHOLDER, renderEmail } from "../_shared/businessEmails.js";
// @ts-ignore: plain JavaScript module shared with the web app
import { appPath } from "../_shared/pageKeys.js";
import { queueBillingEmails } from "../_shared/billingEmails.ts";

export type Json = Record<string, unknown>;
export type Rpc = (fn: string, args: Json) => Promise<{ data: unknown; error: unknown }>;
export type Deps = {
  rpc: Rpc;
  send: (body: Json, idempotencyKey: string) => Promise<{ ok: boolean; status: number; id?: string; error?: string }>;
  from: string | null;          // platform_settings.email_from_address
  canSend: boolean;             // the provider key is set
  appUrl: string | null;        // ZELLA_APP_URL, for the button
  supportEmail: string | null;  // platform_settings.support_email
  linkSecret?: string | null;   // the server key, for the export email's link code (never sent, stored or logged)
  legalAddress?: string | null; // platform_settings.legal_postal_address, the footer's postal address once set (AA30)
};
export type Stats = { notifications: number; queued: number; queueFailed: number; intentsQueued: number; intentsHeld: number; intentsFailed: number; sent: number; sendFailed: number; skippedSend: string | null; purgeSent?: number; purgeFailed?: number };

// Architecture §14 (owner, 30 Oct 2026): automatic emails come from "Zella Voice <no-reply@...>" and always carry
// Reply-To support@, so a reply is never lost. The setting holds the bare address (the n8n senders add the business
// name themselves), so the Zella Voice name is added here; a value that already has a name is kept as it is.
export function senderAddress(from: string): string {
  const f = from.trim();
  return /<[^<>@\s]+@[^<>\s]+>$/.test(f) ? f : `Zella Voice <${f}>`;
}
const EMAIL = /^[^\s@<>",]+@[^\s@<>",]+\.[^\s@<>",]+$/;
export function replyTo(supportEmail: string | null): string | null {
  const s = (supportEmail ?? "").trim();
  return EMAIL.test(s) ? s : null;
}

const arr = (v: unknown): Json[] => (Array.isArray(v) ? v.filter((x) => x && typeof x === "object") as Json[] : []);
const str = (v: unknown) => (typeof v === "string" ? v : "");

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// An emergency (owner decisions, 4 Dec 2026): email N2, always sent to the owners and admins, with the time the
// database wrote on the business's clock (reported_at) and a link that opens the call (call_id, a plain id only);
// without a call of its own it opens the calls list. Never the notification's title or text (PRV-3, COM-5).
function emergencyEmail(n: Json, appUrl: string | null, supportEmail: string | null, legalAddress: string | null) {
  const list = appPath("calls", str(n.business_id));
  const call = UUID.test(str(n.call_id)) ? str(n.call_id).toLowerCase() : "";
  const data: Json = { business: str(n.business_name), role: str(n.role), reportedAt: n.reported_at,
    callPath: call ? `${list}${list.includes("?") ? "&" : "?"}call=${call}` : list, mandatory: true };
  if (appUrl) data.appUrl = appUrl;
  if (supportEmail) data.supportEmail = supportEmail;
  if (legalAddress) data.legalAddress = legalAddress;
  return { ...renderEmail("N2", data as never, { strict: true }), code: "N2" };
}

// the email for one notification and one person
export function notificationEmail(n: Json, appUrl: string | null, supportEmail: string | null, legalAddress: string | null = null) {
  // N2 only when the database named it (email_code) and gave its time: the claim of the version before
  // sql/zella_emergency_alert_email.sql (this worker deployed first, or that file rolled back) and a copy already queued
  // as N1 by an earlier worker both stay N1, under N1's key, so an emergency email always goes out, once.
  if (n.kind === "emergency_call" && n.email_code === "N2" && typeof n.reported_at === "string" && n.reported_at !== "") {
    return emergencyEmail(n, appUrl, supportEmail, legalAddress);
  }
  // only the kind and severity: never the notification's own title or text, which can hold a customer's name or words
  // (COM-5, PRV-3). The email says what kind of thing needs the reader, in neutral words, and links into the app.
  const data: Json = { business: str(n.business_name), role: str(n.role), kind: str(n.kind), severity: str(n.severity),
    pagePath: appPath(str(n.page_key), str(n.business_id)), mandatory: n.severity === "urgent" };
  if (appUrl) data.appUrl = appUrl;
  if (supportEmail) data.supportEmail = supportEmail;
  if (legalAddress) data.legalAddress = legalAddress;
  return { ...renderEmail("N1", data as never, { strict: true }), code: "N1" };
}

// A failure as a fixed code: our own codes (MISSING_FIELD:M18:date) as they are, anything else (a provider's or the
// network's text, which can carry an address) as SEND_FAILED.
function fixedCode(e: unknown): string {
  const m = e instanceof Error ? e.message : "";
  return m.length <= 60 && /^[A-Z][A-Z0-9_]*(:[A-Za-z0-9_]+)*$/.test(m) ? m : "SEND_FAILED";
}

// D-92 (owner, 4 Dec 2026), D-84: the export email (V6) is stored with a dead placeholder where its link goes. As it is
// sent, a 64 character code is made here from the server's key and the email's id (HMAC-SHA-256): nobody without the key
// can work it out, and a retry of the same email is the same email, which the provider's idempotency key needs (CodeAnt on
// #269: a new random code each try would be a changed email under the same key, refused by the provider). Then only its SHA-256 goes to the database (zella_export_link_mint), and
// the link is put into this one send, in memory. The code is never written back, logged or returned, so no stored
// email, log or admin view holds a working link. The link opens the app's /export page, which has a button; the job and
// code ride in the fragment (#j=&t=), which never reaches the server's logs.
async function sha256Hex(s: string): Promise<string> {
  const h = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(h)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
async function hmacHex(secret: string, message: string): Promise<string> {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return [...new Uint8Array(await crypto.subtle.sign("HMAC", key, enc.encode(message)))].map((b) => b.toString(16).padStart(2, "0")).join("");
}
// The app address is a server setting, never a reader's input; it still goes into the email's HTML. So it must be a plain
// https address (a path is fine): one with a quote, a bracket, &, ?, #, a backslash or a space could end the attribute,
// add a parameter or carry a second fragment, and makes no link at all. And every character of the finished link is
// escaped for the HTML copy (CodeAnt on #269, 25 Dec 2026).
const APP_ADDRESS = /^https:\/\/[^\s/"'<>&?#`\\]+(\/[^\s"'<>&?#`\\]*)?$/;
// and it must name its own host: "https://trusted.example@evil.example" is evil.example with a name in front, so an address
// with an @, or one the URL parser reads with a user name or password, makes no link either (CodeAnt on #269)
function appAddressOk(v: string | null | undefined): boolean {
  if (!v || !APP_ADDRESS.test(v) || v.includes("@")) return false;
  try { const u = new URL(v); return u.protocol === "https:" && u.username === "" && u.password === "" && u.hostname !== ""; } catch { return false; }
}
const escHtml = (v: string) => v.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");
async function withExportLink(e: Json, body: Json, d: Deps): Promise<boolean> {
  const html = str(body.html), text = str(body.text);
  if (!html.includes(EXPORT_LINK_PLACEHOLDER) && !text.includes(EXPORT_LINK_PLACEHOLDER)) return true;   // not an export link email
  if (!appAddressOk(d.appUrl)) return false;
  if (!d.linkSecret || !str(e.id)) return false;
  const code = await hmacHex(d.linkSecret, `zella-export-link:${str(e.id)}`);
  const minted = await d.rpc("zella_export_link_mint", { p_email: e.id, p_hash: await sha256Hex(code) });
  const job = (minted.data as Json | null)?.job;
  if (minted.error || typeof job !== "string" || !/^[0-9a-f-]{36}$/.test(job)) return false;
  // in the fragment: a browser never sends it to the server, so no access log, proxy or referrer holds the code
  const link = `${String(d.appUrl).replace(/\/+$/, "")}/export#j=${job}&t=${code}`;
  body.html = html.split(EXPORT_LINK_PLACEHOLDER).join(escHtml(link));
  body.text = text.split(EXPORT_LINK_PLACEHOLDER).join(link);
  return true;
}

export async function runOnce(d: Deps): Promise<Stats> {
  const st: Stats = { notifications: 0, queued: 0, queueFailed: 0, intentsQueued: 0, intentsHeld: 0, intentsFailed: 0, sent: 0, sendFailed: 0, skippedSend: null };

  // 1. notifications -> outbox
  const claimed = await d.rpc("zella_claim_notification_emails", { p_limit: 20 });
  const items = claimed.error ? [] : arr(claimed.data);
  const byNote = new Map<string, Json[]>();
  for (const it of items) byNote.set(str(it.notification_id), [...(byNote.get(str(it.notification_id)) ?? []), it]);
  st.notifications = byNote.size;
  for (const [noteId, people] of byNote) {
    let allQueued = true;
    for (const it of people) {
      try {
        const m = notificationEmail(it, d.appUrl, d.supportEmail, d.legalAddress ?? null);
        const q = await d.rpc("zella_queue_platform_email", {
          p_business: it.business_id, p_code: m.code, p_dedupe_key: `email:${m.code}:${noteId}:${str(it.user_id)}`, p_to: it.to,
          p_subject: m.subject, p_html: m.html, p_text: m.text, p_mandatory: m.mandatory, p_user: it.user_id, p_cc: [],
        });
        if (q.error) throw new Error("queue failed");
        st.queued++;
      } catch {
        st.queueFailed++;
        allQueued = false;
      }
    }
    // handed to the outbox: the outbox tracks the delivery from here. A failure leaves the notification claimed; it is
    // claimed again after 30 minutes, and the key stops a second copy for the people already queued.
    if (allQueued) await d.rpc("zella_finish_owner_email", { p_id: noteId, p_result: "sent", p_note: "queued in the platform outbox" });
  }

  // 1b. every email intent (billing A to I, locations and numbers P and S7) -> outbox, through the one shared worker
  try {
    const c = await queueBillingEmails(async (fn, args) => {
      const r = await d.rpc(fn, args);
      if (r.error) throw new Error(fn === "zella_queue_platform_email" ? "QUEUE_FAILED" : "RPC_FAILED");
      return r.data;
    });
    // pending: a failure that will be tried again (a missing fact is held instead)
    st.intentsQueued = c.queued ?? 0; st.intentsHeld = c.held ?? 0; st.intentsFailed = c.pending ?? 0;
  } catch { st.intentsFailed = 1; }

  // 1c. the data deletion notice (M18, owner decision AA29): queued by the purge itself just before the business is
  // deleted, so it can't wait in the business's own outbox. Sent straight to the owner from its own small queue
  // (zella_purge_notice_claim; nothing is handed out while email_live is off), and the database erases the address as
  // soon as the notice is finished, sent or given up (zella_purge_notice_finish). Without a provider key or a sender
  // nothing is claimed: a claim would spend a try, and five would give the notice up unsent. The error kept is a fixed
  // code (HTTP_422, SEND_FAILED, a render code), never the provider's text, which can carry the address being erased.
  try {
    const pn = d.canSend && d.from ? await d.rpc("zella_purge_notice_claim", { p_limit: 20 }) : null;
    for (const n of pn && !pn.error ? arr(pn.data) : []) {
      let r: { ok: boolean; status: number; id?: string; error?: string };
      try {
        const data: Json = { ...(n.data && typeof n.data === "object" ? n.data as Json : {}), role: "owner", recipientEmail: str(n.to_email) };
        if (d.appUrl) data.appUrl = d.appUrl;
        if (d.supportEmail) data.supportEmail = d.supportEmail;
        if (d.legalAddress) data.legalAddress = d.legalAddress;
        const m = renderEmail("M18", data as never, { strict: true });
        const s = await d.send({ from: d.from!, to: [str(n.to_email)], subject: m.subject, html: m.html, text: m.text }, `purge:${str(n.id)}`);
        r = s.ok ? s : { ok: false, status: s.status, error: s.status ? `HTTP_${s.status}` : "SEND_FAILED" };
      } catch (e) { r = { ok: false, status: 0, error: fixedCode(e) }; }
      await d.rpc("zella_purge_notice_finish", { p_id: n.id, p_claim_token: n.claim_token, p_ok: r.ok, p_provider_id: r.id ?? null, p_error: r.ok ? null : (r.error ?? "SEND_FAILED") });
      if (r.ok) st.purgeSent = (st.purgeSent ?? 0) + 1; else st.purgeFailed = (st.purgeFailed ?? 0) + 1;
    }
  } catch { st.purgeFailed = (st.purgeFailed ?? 0) + 1; }

  // 2. outbox -> provider
  if (!d.canSend || !d.from) { st.skippedSend = !d.canSend ? "no_provider_key" : "no_sender_address"; return st; }
  const due = await d.rpc("zella_claim_platform_emails", { p_limit: 20 });
  for (const e of due.error ? [] : arr(due.data)) {
    const body: Json = { from: senderAddress(d.from), to: [str(e.to_email)], subject: str(e.subject), html: str(e.html), text: str(e.text_body) };
    const reply = replyTo(d.supportEmail);
    if (reply) body.reply_to = reply;
    if (Array.isArray(e.cc) && e.cc.length) body.cc = e.cc;
    let r: { ok: boolean; status: number; id?: string; error?: string };
    let linked = false;
    try { linked = await withExportLink(e, body, d); } catch { linked = false; }
    if (!linked) r = { ok: false, status: 0, error: "EXPORT_LINK_UNAVAILABLE" };   // never sent without its link (nor with the placeholder)
    else try { r = await d.send(body, `${str(e.business_id)}:${str(e.dedupe_key)}`); } catch { r = { ok: false, status: 0, error: "provider unreachable" }; }
    await d.rpc("zella_finish_platform_email", {
      p_id: e.id, p_claim_token: e.claim_token, p_ok: r.ok, p_provider_id: r.id ?? null, p_error: r.ok ? null : (r.error ?? `HTTP ${r.status}`),
    });
    if (r.ok) st.sent++; else st.sendFailed++;
  }
  return st;
}
