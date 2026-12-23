// Zella Voice: the signup number worker (ARCHITECTURE §10.21.6, D-351, D-356). Nobody starts a signup's first number by
// hand: woken every minute by the zella_signup_number_worker job (only with number buying on, its address set and
// something due) with the X-Zella-Secret header from the Vault, which the database checks. verify_jwt is off: the secret
// header is the proof. Off (503) until the Telnyx key and the server key are set.
//   1. searches: the database hands out at most 5 claimed searches a run (zella_signup_number_claim). For each, Telnyx is
//      searched for a local number with calls and texts: in the chosen area code, then in the business's city in its
//      state, then anywhere in its state. Found: zella_signup_number_found (ordered and approved with the signup, D-351).
//      None anywhere: zella_signup_number_none (the owners are alerted; a person picks one). A search that didn't work
//      (refused, unreadable, no answer, or the order refused): zella_signup_number_error (tried again later).
//   2. checks: every purchase whose outcome isn't known (also the Numbers page's) is looked up at Telnyx, adopted when it is
//      there, and only sent once more when it is proven absent (checkPurchases; sql/zella_signup_provision.sql, 7e).
//   3. placing: approved signup orders (zella_signup_number_place_claim, the number orders' own claim, once) are bought
//      with the same code as the Numbers page (_shared/telnyxNumbers.ts) and recorded (zella_signup_number_place_finish).
// The database decides every rule: the switch (NN-3), the area code or state, one number per signup, the allowance.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { rpcClient, type Rpc } from "../_shared/billingWorker.ts";
import { ProviderLost, checkPurchases, makeSend, placePurchase, providerConfig, searchAvailable, type ProviderConfig, type ProviderEnv, type Send } from "../_shared/telnyxNumbers.ts";

type Json = Record<string, unknown>;
export type Search = { job: string; token: string; area_code: string | null; city: string; state: string };
const STATE = /^[A-Z]{2}$/;
const AREA = /^[2-9]\d{2}$/;

// One search, in order: the area code, then the city in the state, then the state. Returns what the database is told.
export async function searchOne(send: Send, s: Search): Promise<{ found?: { e164: string; rule: "area_code" | "same_state"; region?: string }; none?: string[]; error?: string }> {
  const tries: { label: string; by: { areaCode?: string; locality?: string; state?: string }; rule: "area_code" | "same_state" }[] = [];
  if (s.area_code && AREA.test(s.area_code)) tries.push({ label: s.area_code, by: { areaCode: s.area_code }, rule: "area_code" });
  if (STATE.test(s.state)) {
    if (s.city.trim()) tries.push({ label: `${s.city.trim().slice(0, 40)}, ${s.state}`, by: { locality: s.city.trim().slice(0, 60), state: s.state }, rule: "same_state" });
    tries.push({ label: s.state, by: { state: s.state }, rule: "same_state" });
  }
  if (!tries.length) return { error: "No area code or state to search in" };
  const tried: string[] = [];
  for (const t of tries) {
    let r;
    try { r = await searchAvailable(send, { ...t.by, limit: 5 }); }
    catch (e) { if (e instanceof ProviderLost) return { error: e.message }; throw e; }
    if (r.kind !== "rows") return { error: r.error };
    tried.push(t.label);
    // the first number that fits the rule: in the area code, or in the business's state as Telnyx reports it
    const pick = r.rows.find((n) => t.rule === "area_code" ? n.e164.startsWith(`+1${s.area_code}`) : n.state.toUpperCase() === s.state && /^\+1[2-9]\d{9}$/.test(n.e164));
    if (pick) return { found: { e164: pick.e164, rule: t.rule, region: t.rule === "same_state" ? s.state : undefined } };
  }
  return { none: tried };
}

export type Deps = { rpc: Rpc; send: Send; cfg: ProviderConfig; vapiCredential: () => Promise<string> };

export async function runOnce(d: Deps): Promise<Json> {
  const out = { checked: 0, searched: 0, found: 0, none: 0, errors: 0, placed: 0, unresolved: 0 };
  // first the purchases whose outcome isn't known (this worker's and the Numbers page's): looked up, never sent blindly
  out.checked = await checkPurchases(d.send, d.cfg, d.vapiCredential, d.rpc).catch((e) => { console.error("purchase checks failed", (e as Error).message?.slice(0, 200)); return 0; });
  const searches = (await d.rpc("zella_signup_number_claim", { p_limit: 3 }) ?? []) as Search[];
  for (const s of Array.isArray(searches) ? searches : []) {
    out.searched++;
    const r = await searchOne(d.send, s);
    try {
      if (r.found) {
        await d.rpc("zella_signup_number_found", { p_job: s.job, p_token: s.token, p_e164: r.found.e164, p_rule: r.found.rule, p_region: r.found.region ?? null });
        out.found++;
      } else if (r.none) {
        await d.rpc("zella_signup_number_none", { p_job: s.job, p_token: s.token, p_tried: r.none });
        out.none++;
      } else {
        await d.rpc("zella_signup_number_error", { p_job: s.job, p_token: s.token, p_error: r.error ?? "error" });
        out.errors++;
      }
    } catch (e) {
      // the order was refused (the allowance, a number already taken): counted as a search that didn't work, tried again
      out.errors++;
      await d.rpc("zella_signup_number_error", { p_job: s.job, p_token: s.token, p_error: (e as Error).message.slice(0, 200) }).catch(() => {});
    }
  }
  // placing: each approved order is claimed once by the database, bought, and the answer recorded
  const orders = (await d.rpc("zella_signup_number_place_claim", { p_limit: 3 }) ?? []) as { job: string; order: Json }[];
  for (const p of Array.isArray(orders) ? orders : []) {
    const done = await placePurchase(d.send, d.cfg, await d.vapiCredential(), p.order, d.rpc);
    if (!done) { out.unresolved++; continue; }   // not known yet: it stays recorded and a later run looks it up
    const [outcome, res] = done;
    await d.rpc("zella_signup_number_place_finish", { p_job: p.job, p_order: p.order.id, p_outcome: outcome,
      p_order_id: res.orderId ?? null, p_number_id: res.numberId ?? null, p_vapi_id: res.vapiId ?? null, p_error: res.error ?? null });
    out.placed++;
  }
  return out;
}

export async function handle(req: Request, env: ProviderEnv = Deno.env, fetchImpl: typeof fetch = fetch): Promise<Response> {
  if (req.method !== "POST") return new Response("method not allowed", { status: 405 });
  const serverKey = env.get("ZELLA_SERVER_SECRET_KEY");
  const url = env.get("SUPABASE_URL");
  const cfg = providerConfig(env);
  if (!serverKey || !url || !cfg.telnyxKey) return new Response("signup number worker not configured", { status: 503 });
  await req.body?.cancel();
  const rpc = rpcClient(url, serverKey, fetchImpl);
  const given = req.headers.get("x-zella-secret") ?? "";
  if (given.length < 32 || given.length > 200 || (await rpc("zella_signup_number_worker_check", { p_secret: given }).catch(() => false)) !== true) {
    return new Response("not allowed", { status: 401 });
  }
  const vapiCredential = async () => {
    if (cfg.vapiCredentialId) return cfg.vapiCredentialId;
    const v = await rpc("zella_setting", { p_key: "vapi_telnyx_credential_id", p_default: "" }).catch(() => "");
    return typeof v === "string" ? v.trim().slice(0, 100) : "";
  };
  try {
    return Response.json(await runOnce({ rpc, send: makeSend(cfg, fetchImpl), cfg, vapiCredential }));
  } catch (e) {
    console.error("signup number worker run failed", e instanceof Error ? e.message.slice(0, 200) : "error");
    return new Response("error", { status: 500 });
  }
}

if (import.meta.main) Deno.serve((req) => handle(req));
