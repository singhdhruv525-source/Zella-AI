// document-link: opens one of our own documents (a receipt or a confirmation, owner decision MA4) for the signed link in
// an email: /documents?d=<document>&t=<64 character code>. Public (no sign in): the link's code is the only key, so the
// database checks it (zella_document_open, sql/zella_email_documents.sql): one document of one business, made for this
// exact document, not expired; the code itself is never stored, only its SHA-256 (SEC-16). Order (§6.3): size, method,
// shape of the input, rate limits per address and per link, then the database; answers are small and never carry
// internals (SEC-14). The app's document page (web/src/DocumentPage.jsx) renders the facts with the shared
// _shared/businessDocuments.js and prints them; this function returns data only, never a page.
export type Json = Record<string, unknown>;
export type Deps = {
  rpc: (fn: string, args: Json) => Promise<{ data: unknown; error: { message?: string } | null }>;
  limit: (keys: [string, number][]) => Promise<"ok" | "limited" | "unavailable">;
  ip: string;
};
export type Answer = { status: number; body: Json };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const CODE = /^[0-9a-f]{64}$/;
const MESSAGES: Record<string, string> = {
  invalid: "This link doesn't open a document. Check that the whole link was copied, or open Settings > Billing in Zella Voice.",
  expired: "This link has expired. Open Settings > Billing in Zella Voice for a fresh one.",
  busy: "Too many tries. Please wait a minute and try again.",
  unavailable: "This page can't open right now. Please try again in a minute.",
};
const no = (status: number, reason: keyof typeof MESSAGES): Answer => ({ status, body: { ok: false, reason, error: MESSAGES[reason] } });

// the input is checked before anything is read: an object with exactly a document id and a code
export function parse(raw: string | null): { document: string; token: string } | null {
  if (raw === null || raw.length > 2000) return null;
  let b: unknown;
  try { b = JSON.parse(raw); } catch { return null; }
  if (!b || typeof b !== "object" || Array.isArray(b)) return null;
  const o = b as Json;
  if (Object.keys(o).some((k) => k !== "document" && k !== "token")) return null;
  const document = typeof o.document === "string" ? o.document.trim().toLowerCase() : "";
  const token = typeof o.token === "string" ? o.token.trim().toLowerCase() : "";
  return UUID.test(document) && CODE.test(token) ? { document, token } : null;
}

export async function open(method: string, raw: string | null, d: Deps): Promise<Answer> {
  if (method !== "POST") return { status: 405, body: { ok: false, reason: "method" } };
  if (raw === null) return { status: 413, body: { ok: false, reason: "too_large" } };
  const input = parse(raw);
  if (!input) return no(400, "invalid");
  const limited = await d.limit([[`doclink:ip:${d.ip}`, 30], [`doclink:token:${input.token.slice(0, 16)}`, 20]]);
  if (limited === "unavailable") return no(503, "unavailable");
  if (limited === "limited") return no(429, "busy");
  const r = await d.rpc("zella_document_open", { p_document: input.document, p_token: input.token });
  if (r.error) {
    const m = String(r.error.message ?? "");
    if (/LINK_EXPIRED/.test(m)) return no(410, "expired");
    if (/LINK_INVALID/.test(m)) return no(404, "invalid");
    return no(503, "unavailable");
  }
  const doc = r.data as Json | null;
  if (!doc || typeof doc !== "object" || typeof doc.kind !== "string") return no(404, "invalid");
  // only what the page shows: the kind, the reference, the fixed facts, the business's name and address, the expiry
  return { status: 200, body: { ok: true, document: { kind: doc.kind, ref: doc.ref, facts: doc.facts, business: doc.business, linkExpires: doc.linkExpires, ...(typeof doc.legalAddress === "string" ? { legalAddress: doc.legalAddress } : {}) } } };
}
