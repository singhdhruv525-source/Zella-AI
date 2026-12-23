// Telnyx number search and purchase, shared by the admin Numbers page (owner-provision-business providers.ts) and the
// signup number worker (signup-number-worker, D-351 and D-356). One copy of the provider calls, so both buy a number the
// same way: search with voice and texting, record the attempt, order it with our customer reference, then add it to Vapi
// with the saved Telnyx credential. Telnyx has NO idempotency key on POST /number_orders (its documentation, read
// 22 Dec 2026), so an order whose answer was lost is never sent again blindly: it is looked up first (checkPurchases). Never a shared messaging profile (NN-8, D-293). Keys never leave the server.

type Json = Record<string, unknown>;

export const DEFAULT_TELNYX = "https://api.telnyx.com/v2";
export const DEFAULT_VAPI = "https://api.vapi.ai";
export const PROVIDER_TIMEOUT_MS = 10_000;

export type ProviderEnv = { get(key: string): string | undefined };

// A provider address: https only, or http on this machine (local fakes in tests). Anything else falls back to the
// provider's real address, so a typo never sends a key somewhere unexpected.
export function providerBase(value: string | undefined, fallback: string): string {
  const v = (value ?? "").trim().replace(/\/+$/, "");
  if (!v) return fallback;
  try {
    const u = new URL(v);
    if (u.protocol === "https:" || (u.protocol === "http:" && ["127.0.0.1", "localhost"].includes(u.hostname))) return v;
  } catch { /* fall through */ }
  return fallback;
}

export function providerConfig(env: ProviderEnv) {
  const val = (k: string) => (env.get(k) ?? "").trim();
  return {
    telnyxKey: val("TELNYX_API_KEY"), vapiKey: val("VAPI_API_KEY"),
    telnyxBase: providerBase(env.get("TELNYX_API_BASE"), DEFAULT_TELNYX), vapiBase: providerBase(env.get("VAPI_API_BASE"), DEFAULT_VAPI),
    connectionId: val("TELNYX_CONNECTION_ID"), messagingProfileId: val("TELNYX_MESSAGING_PROFILE_ID"), vapiCredentialId: val("VAPI_TELNYX_CREDENTIAL_ID"),
  };
}
export type ProviderConfig = ReturnType<typeof providerConfig>;

export const clip = (v: unknown, max = 300) => (typeof v === "string" ? v.slice(0, max) : v == null ? null : String(v).slice(0, max));

// What a provider said went wrong, in at most 300 characters, without echoing anything we sent.
export function providerMessage(body: unknown, status: number): string {
  const b = (body && typeof body === "object" ? body : {}) as Json;
  const errs = Array.isArray(b.errors) ? b.errors as Json[] : [];
  const m = errs[0]?.detail ?? errs[0]?.title ?? b.message ?? b.error;
  return `${status}: ${clip(Array.isArray(m) ? m.join("; ") : m ?? "no details")}`;
}

export class ProviderLost extends Error {}   // the request may have reached the provider, but no answer came back

export type SendResult = { ok: boolean; status: number; body: Json; unreadable: boolean };
export type Send = (which: "telnyx" | "vapi", path: string, init?: RequestInit) => Promise<SendResult>;

export function makeSend(cfg: ProviderConfig, fetchImpl: typeof fetch, timeoutMs = PROVIDER_TIMEOUT_MS): Send {
  return async (which, path, init = {}) => {
    const base = which === "telnyx" ? cfg.telnyxBase : cfg.vapiBase;
    const key = which === "telnyx" ? cfg.telnyxKey : cfg.vapiKey;
    let res: Response;
    try {
      res = await fetchImpl(`${base}${path}`, {
        ...init,
        headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json", Accept: "application/json" },
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch (e) {
      throw new ProviderLost(`${which === "telnyx" ? "Telnyx" : "Vapi"} didn't answer (${(e as Error).name})`);
    }
    // an answer that can't be read is marked unreadable, never taken as an empty success
    let unreadable = false;
    const body = res.status === 204 ? {} : await res.json().catch(() => { unreadable = true; return {}; });
    return { ok: res.ok, status: res.status, body: body as Json, unreadable };
  };
}

export type FoundNumber = { e164: string; region: string; state: string; monthly: unknown; upfront: unknown; currency: unknown };
// A search answer: rows, or why there are none. "refused" and "unreadable" are never "no numbers": a search that didn't
// work is tried again, only a real empty list means nothing is available.
export type SearchOutcome = { kind: "rows"; rows: FoundNumber[] } | { kind: "refused"; error: string } | { kind: "unreadable"; error: string };

const US_STATES = "AL Alabama,AK Alaska,AZ Arizona,AR Arkansas,CA California,CO Colorado,CT Connecticut,DE Delaware,DC District of Columbia,FL Florida,GA Georgia,HI Hawaii,ID Idaho,IL Illinois,IN Indiana,IA Iowa,KS Kansas,KY Kentucky,LA Louisiana,ME Maine,MD Maryland,MA Massachusetts,MI Michigan,MN Minnesota,MS Mississippi,MO Missouri,MT Montana,NE Nebraska,NV Nevada,NH New Hampshire,NJ New Jersey,NM New Mexico,NY New York,NC North Carolina,ND North Dakota,OH Ohio,OK Oklahoma,OR Oregon,PA Pennsylvania,RI Rhode Island,SC South Carolina,SD South Dakota,TN Tennessee,TX Texas,UT Utah,VT Vermont,VA Virginia,WA Washington,WV West Virginia,WI Wisconsin,WY Wyoming"
  .split(",").map((x) => [x.slice(0, 2), x.slice(3).toUpperCase()]);
// Telnyx's documentation doesn't say whether a state comes back as its letters or its name, so both are read
const stateCode = (v: unknown): string => {
  const t = typeof v === "string" ? v.trim().toUpperCase() : "";
  return US_STATES.find(([code, name]) => t === code || t === name)?.[0] ?? "";
};

// Available US local numbers with voice and texting: by area code, or by city and state, or by state alone.
export async function searchAvailable(send: Send, by: { areaCode?: string; locality?: string; state?: string; limit?: number }): Promise<SearchOutcome> {
  const q = new URLSearchParams({ "filter[country_code]": "US", "filter[phone_number_type]": "local", "filter[best_effort]": "false", "filter[limit]": String(Math.min(Math.max(by.limit ?? 10, 1), 20)) });
  if (by.areaCode) q.set("filter[national_destination_code]", by.areaCode);
  if (by.locality) q.set("filter[locality]", by.locality);
  if (by.state) q.set("filter[administrative_area]", by.state);
  q.append("filter[features][]", "voice"); q.append("filter[features][]", "sms");
  const r = await send("telnyx", `/available_phone_numbers?${q}`);   // a lost answer throws ProviderLost to the caller
  if (!r.ok) return { kind: "refused", error: `Telnyx refused the search (${providerMessage(r.body, r.status)})` };
  if (r.unreadable || !Array.isArray(r.body.data)) return { kind: "unreadable", error: "Telnyx sent an answer that can't be read. Nothing was searched; try again." };
  const has = (n: Json, f: string) => !Array.isArray(n.features) || (n.features as Json[]).some((x) => x?.name === f);
  const rows = (r.body.data as Json[]).filter((n) => n.best_effort !== true && has(n, "voice") && has(n, "sms")).map((n) => {
    const info = Array.isArray(n.region_information) ? n.region_information as Json[] : [];
    const region = info.map((x) => x.region_name).filter(Boolean).join(", ");
    const state = info.find((x) => x.region_type === "state")?.region_name;
    const cost = (n.cost_information ?? {}) as Json;
    return { e164: clip(n.phone_number, 20) as string, region: clip(region, 100) as string, state: stateCode(state),
      monthly: cost.monthly_cost ?? null, upfront: cost.upfront_cost ?? null, currency: cost.currency ?? null };
  }).filter((n) => typeof n.e164 === "string" && /^\+[1-9]\d{7,14}$/.test(n.e164));
  return { kind: "rows", rows };
}

// ---- one purchase, never two. Telnyx: POST /number_orders isn't idempotent and answers "pending", "success" or
// "failure"; its retries guide says a purchase POST that got no answer must be reconciled, never repeated, and that no
// idempotency header may be sent to an endpoint that doesn't declare one. So:
//   1. the attempt (the order, its number and reference) is recorded before the POST (zella_number_order_attempt_start,
//      which lets exactly one caller send); if it can't be recorded, nothing is sent;
//   2. anything but a clear answer leaves the order 'placing' (nothing else can be bought for that business meanwhile) and
//      due for a check; a crash does too, since the record is already there;
//   3. a check looks the order up by our reference, then the number on the account. Found: adopted. Still processing:
//      looked at again. Not found: only after 30 minutes and four clean checks in a row may it be sent once more, for the
//      same number. Unclear, or three failed lookups: it stops, the owners get one urgent alert, a person decides.
// The database keeps the counts and the waits (sql/zella_signup_provision.sql, 7e); this file only asks and tells.

export type PurchaseRpc = (fn: string, args: Json) => Promise<unknown>;
export const orderReference = (o: Json) => `zella-voice-${o.id}`;
const errorCode = (body: Json) => String((Array.isArray(body.errors) ? body.errors as Json[] : [])[0]?.code ?? "");
const NUMBER_TAKEN = ["85001", "85006"];                 // no longer available; already reserved
const UNKNOWN_STATUS = (s: number) => s >= 500 || s < 400 || [408, 409, 425, 429].includes(s);   // may or may not have been processed

type Sent = { kind: "bought" | "refused" | "unresolved"; orderId?: string | null; numberId?: string | null; error?: string };
const firstId = (o: Json) => clip(((Array.isArray(o.phone_numbers) ? o.phone_numbers[0] : null) as Json | null)?.id, 100);

async function sendOrder(send: Send, cfg: ProviderConfig, o: Json): Promise<Sent> {
  const body: Json = { phone_numbers: [{ phone_number: o.e164 }], customer_reference: orderReference(o) };
  if (cfg.connectionId) body.connection_id = cfg.connectionId;
  let t: SendResult;
  try { t = await send("telnyx", "/number_orders", { method: "POST", body: JSON.stringify(body) }); }
  catch (e) { return { kind: "unresolved", error: e instanceof ProviderLost ? e.message : "Stopped before Telnyx's answer was read" }; }
  if (!t.ok) {
    if (UNKNOWN_STATUS(t.status)) return { kind: "unresolved", error: `Telnyx didn't confirm the order (${providerMessage(t.body, t.status)})` };
    if (NUMBER_TAKEN.includes(errorCode(t.body))) return { kind: "refused", error: `This number was taken before it could be bought (${providerMessage(t.body, t.status)})` };
    return { kind: "refused", error: `Telnyx refused the order (${providerMessage(t.body, t.status)})` };
  }
  const d = (t.body.data ?? {}) as Json, orderId = clip(d.id, 100);
  if (d.status === "failure") return { kind: "refused", orderId, error: "Telnyx couldn't complete the order" };
  if (t.unreadable || d.status !== "success") {
    return { kind: "unresolved", orderId, error: d.status === "pending" ? "Telnyx accepted the order and is still processing it" : "Telnyx's answer couldn't be read" };
  }
  return { kind: "bought", orderId, numberId: firstId(d) };
}

// Bought: the number is added to Vapi (when the Telnyx credential is saved there). An adopted order may have been added
// already by the caller that crashed, so Vapi is asked first and the number is never added twice.
async function linkBought(send: Send, credentialId: string, o: Json, out: Json, adopted: boolean): Promise<[string, Json]> {
  if (!credentialId) return ["completed", { ...out, error: "Bought at Telnyx, but not linked to the AI receptionist yet because the voice connection for Telnyx numbers isn't set up. Link the number once it is." }];
  try {
    if (adopted) {
      const g = await send("vapi", "/phone-number?limit=1000");
      if (!g.ok || g.unreadable || !Array.isArray(g.body)) return ["completed", { ...out, error: "Bought at Telnyx, but Vapi didn't list its numbers, so it wasn't added there. Link the number on Numbers." }];
      const there = (g.body as unknown as Json[]).find((n) => n.number === o.e164);
      if (there) return ["completed", { ...out, vapiId: clip(there.id, 100) }];
    }
    const v = await send("vapi", "/phone-number", { method: "POST", body: JSON.stringify({ provider: "telnyx", number: o.e164, credentialId, name: `Zella Voice ${o.e164}` }) });
    if (!v.ok) return ["completed", { ...out, error: `Bought at Telnyx, but adding it to Vapi failed (${providerMessage(v.body, v.status)})` }];
    return ["completed", { ...out, vapiId: clip(v.body.id, 100) }];
  } catch (e) {
    if (e instanceof ProviderLost) return ["needs_check", { ...out, error: `Bought at Telnyx; ${e.message} when adding it. Check the Vapi dashboard.` }];
    throw e;
  }
}

// Buys one approved number the caller has claimed ('placing'). Returns the outcome to record (completed, failed or
// needs_check), or null while it isn't known: the order then stays 'placing' and checkPurchases finds out.
export async function placePurchase(send: Send, cfg: ProviderConfig, credentialId: string, o: Json, rpc: PurchaseRpc): Promise<[string, Json] | null> {
  let mine: Json;
  try { mine = (await rpc("zella_number_order_attempt_start", { p_order: o.id }) ?? {}) as Json; }
  catch { return ["failed", { error: "The purchase couldn't be recorded first. Nothing was sent to Telnyx; ask again." }]; }
  if (mine.send !== true) return null;   // another caller has sent it, or a check is due
  const s = await sendOrder(send, cfg, o);
  if (s.kind === "refused") return ["failed", { orderId: s.orderId ?? null, error: s.error }];
  if (s.kind === "bought") return await linkBought(send, credentialId, o, { orderId: s.orderId ?? null, numberId: s.numberId ?? null }, false);
  // not known: said on the order; if even this can't be written, the recorded attempt is due for a check by itself
  await rpc("zella_number_order_attempt_unresolved", { p_order: o.id, p_error: s.error, p_order_id: s.orderId ?? null }).catch(() => null);
  return null;
}

type Found = { kind: "bought" | "pending"; orderId: string | null; numberId: string | null } | { kind: "dead" | "unclear" | "lookup_failed"; error: string } | { kind: "absent" };

// What Telnyx has for this order: its orders with our reference, then the number on the account. Reads only.
export async function findPurchase(send: Send, o: Json, sends = 1): Promise<Found> {
  const ref = orderReference(o), e164 = String(o.e164);
  const list = async (path: string, what: string): Promise<Json[] | string> => {
    let r: SendResult;
    try { r = await send("telnyx", path); } catch (e) { if (e instanceof ProviderLost) return e.message; throw e; }
    if (!r.ok) return `Telnyx refused to list its ${what} (${providerMessage(r.body, r.status)})`;
    return r.unreadable || !Array.isArray(r.body.data) ? `Telnyx's list of ${what} couldn't be read` : r.body.data as Json[];
  };
  const orders = await list(`/number_orders?${new URLSearchParams({ "filter[customer_reference]": ref, "page[size]": "250" })}`, "orders");
  if (typeof orders === "string") return { kind: "lookup_failed", error: orders };
  // the filter is checked, not trusted: an answer with only other people's orders proves nothing about ours
  const ours = orders.filter((x) => x.customer_reference === ref);
  if (orders.length && !ours.length) return { kind: "lookup_failed", error: "Telnyx listed other orders than the one asked for" };
  if (ours.some((x) => !(Array.isArray(x.phone_numbers) ? x.phone_numbers as Json[] : []).some((n) => n.phone_number === e164))) {
    return { kind: "unclear", error: "Telnyx has an order with our reference for another number" };
  }
  const live = ours.filter((x) => x.status !== "failure" && x.status !== "cancelled");
  if (live.length > 1) return { kind: "unclear", error: `Telnyx has ${live.length} orders with our reference` };
  if (live.length === 1) {
    const x = live[0];
    if (x.status !== "success" && x.status !== "pending") return { kind: "unclear", error: "Telnyx's order has a state we don't know" };
    return { kind: x.status === "success" ? "bought" : "pending", orderId: clip(x.id, 100), numberId: firstId(x) };
  }
  const numbers = await list(`/phone_numbers?${new URLSearchParams({ "filter[phone_number]": e164.replace(/\D/g, "") })}`, "numbers");
  if (typeof numbers === "string") return { kind: "lookup_failed", error: numbers };
  const owned = numbers.find((n) => n.phone_number === e164 && !["purchase-failed", "deleted", "ported-out"].includes(String(n.status)));
  if (owned) {
    if (owned.customer_reference !== ref) return { kind: "unclear", error: "The number is already on the Telnyx account, but not from this order" };
    return { kind: owned.status === "purchase-pending" ? "pending" : "bought", orderId: null, numberId: clip(owned.id, 100) };
  }
  return ours.length >= sends ? { kind: "dead", error: "Telnyx couldn't complete the order" } : { kind: "absent" };
}

// The due checks of purchases whose outcome isn't known (both callers' orders), at most `limit` a run. The database hands
// each to one worker at a time and decides what a result means: wait, send once more, or stop for a person.
export async function checkPurchases(send: Send, cfg: ProviderConfig, vapiCredential: () => Promise<string>, rpc: PurchaseRpc, limit = 3): Promise<number> {
  const due = (await rpc("zella_number_order_check_claim", { p_limit: limit }) ?? []) as { order: Json; token: string; sends: number }[];
  let settled = 0;
  for (const c of Array.isArray(due) ? due : []) {
    const o = c.order;
    const settle = async ([outcome, r]: [string, Json]) => {
      await rpc("zella_number_order_settle", { p_order: o.id, p_outcome: outcome, p_order_id: r.orderId ?? null, p_number_id: r.numberId ?? null, p_vapi_id: r.vapiId ?? null, p_error: r.error ?? null });
      settled++;
    };
    try {
      const f = await findPurchase(send, o, c.sends);
      if (f.kind === "bought") { await settle(await linkBought(send, await vapiCredential(), o, { orderId: f.orderId, numberId: f.numberId }, true)); continue; }
      if (f.kind === "dead") { await settle(["failed", { error: f.error }]); continue; }
      const d = (await rpc("zella_number_order_check_result", { p_order: o.id, p_token: c.token, p_result: f.kind,
        p_error: "error" in f ? f.error : null, p_order_id: "orderId" in f ? f.orderId : null }) ?? {}) as Json;
      if (d.next === "stop") { await settle(["needs_check", { error: d.error }]); continue; }
      if (d.next !== "send") continue;
      // proven absent: the same number, once more (the database recorded this send before saying so)
      const s = await sendOrder(send, cfg, o);
      if (s.kind === "bought") await settle(await linkBought(send, await vapiCredential(), o, { orderId: s.orderId ?? null, numberId: s.numberId ?? null }, false));
      else if (s.kind === "refused") await settle(["failed", { orderId: s.orderId ?? null, error: s.error }]);
      else await rpc("zella_number_order_attempt_unresolved", { p_order: o.id, p_error: s.error, p_order_id: s.orderId ?? null });
    } catch (e) {
      console.error("number order check failed", e instanceof Error ? e.message.slice(0, 200) : "error");   // still recorded: due again
    }
  }
  return settled;
}
