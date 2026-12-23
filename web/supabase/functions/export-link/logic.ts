// export-link (D-92, owner, 4 Dec 2026): the link in the "Your data export is ready" email (V6) opens the app's page
// /export#j=<export>&t=<64 character code> (the fragment: never in a request URL), which has one "Download your export" button. Only that button's POST comes
// here, so a mail scanner or a link preview that opens the link gets nothing (SEC-20). Public (no sign in): the code is
// the only key. It is hashed here, and only the SHA-256 goes to the database (zella_export_link_open,
// sql/zella_export_owner_delivery.sql), which keeps only hashes and checks one export of one business,
// sent in the last 24 hours and stopped at once when the export ends (D-368), the export still there and the owner who asked
// still an owner, and audits the download (never the code).
// Order (§6.3): method, size, shape of the input, rate limits per address and per link, then the database. Answers
// are small and never carry internals (SEC-14). The files are handed out as links that last 5 minutes.
export type Json = Record<string, unknown>;
export type Deps = {
  rpc: (fn: string, args: Json) => Promise<{ data: unknown; error: { message?: string } | null }>;
  // download: Storage answers with Content-Disposition: attachment, so a link to another origin still downloads
  sign: (paths: string[], seconds: number, opts: { download: true }) => Promise<{ path: string; url: string }[]>;
  limit: (keys: [string, number][]) => Promise<"ok" | "limited" | "unavailable">;
  ip: string;
};
export type Answer = { status: number; body: Json };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const CODE = /^[0-9a-f]{64}$/;
export const LINK_SECONDS = 300;
// what the page shows, in plain words, with how to get a new export (D-368, UX-2); never why an export ended beyond that
const AGAIN = "Sign in to Zella Voice, open Settings, then Data management, and ask for a new export.";
export const MESSAGES: Record<string, string> = {
  expired: `This link has expired. A link to an export works for 24 hours after we email it. ${AGAIN}`,
  ended: `This link has stopped working, because the export it opened has ended. ${AGAIN}`,
  invalid: `This link doesn't open an export. Check that you copied the whole link from the email. If you still need your data: ${AGAIN}`,
  busy: "Too many tries. Please wait a minute and try again.",
  unavailable: "Your export can't open right now. Nothing has changed. Please try again in a minute.",
};
const no = (status: number, reason: string): Answer => ({ status, body: { ok: false, reason, ...(MESSAGES[reason] ? { message: MESSAGES[reason] } : {}) } });

export async function sha256Hex(s: string): Promise<string> {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// exactly an export id and a code, nothing else
export function parse(raw: string | null): { job: string; token: string } | null {
  if (raw === null || raw.length > 2000) return null;
  let b: unknown;
  try { b = JSON.parse(raw); } catch { return null; }
  if (!b || typeof b !== "object" || Array.isArray(b)) return null;
  const o = b as Json;
  if (Object.keys(o).some((k) => k !== "job" && k !== "token")) return null;
  const job = typeof o.job === "string" ? o.job.trim().toLowerCase() : "";
  const token = typeof o.token === "string" ? o.token.trim().toLowerCase() : "";
  return UUID.test(job) && CODE.test(token) ? { job, token } : null;
}

export async function open(method: string, raw: string | null, d: Deps): Promise<Answer> {
  if (method !== "POST") return { status: 405, body: { ok: false, reason: "method" } };
  if (raw === null) return no(413, "too_large");
  const input = parse(raw);
  if (!input) return no(400, "invalid");
  const hash = await sha256Hex(input.token);
  const limited = await d.limit([[`exportlink:ip:${d.ip}`, 20], [`exportlink:link:${hash.slice(0, 16)}`, 10]]);
  if (limited === "unavailable") return no(503, "unavailable");
  if (limited === "limited") return no(429, "busy");
  let r: Awaited<ReturnType<Deps["rpc"]>>;
  try { r = await d.rpc("zella_export_link_open", { p_job: input.job, p_hash: hash }); } catch { return no(503, "unavailable"); }
  if (r.error) {
    const m = String(r.error.message ?? "");
    if (/LINK_EXPIRED/.test(m)) return no(410, "expired");
    if (/LINK_ENDED/.test(m)) return no(410, "ended");
    if (/LINK_INVALID/.test(m)) return no(404, "invalid");
    return no(503, "unavailable");
  }
  const out = r.data as Json | null;
  const paths = Array.isArray(out?.paths) ? (out!.paths as unknown[]).filter((p): p is string => typeof p === "string" && p.startsWith(`${input.job}/`)) : [];
  if (paths.length === 0) return no(404, "invalid");
  let files: { path: string; url: string }[];
  try { files = await d.sign(paths, LINK_SECONDS, { download: true }); } catch { return no(503, "unavailable"); }
  if (files.length !== paths.length) return no(503, "unavailable");   // never a partial export shown as ready
  return { status: 200, body: { ok: true, business: typeof out?.business === "string" ? out.business : null,
    files: files.map((f) => ({ name: f.path.split("/").slice(1).join("/"), url: f.url })), seconds: LINK_SECONDS } };
}
