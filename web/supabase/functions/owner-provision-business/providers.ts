// Admin dashboard: buying and releasing phone numbers through Telnyx and Vapi, and the providers' own error logs
// (docs/archive/ADMIN_AUDIT_2026-11-16.md VOICE-PROVIDERS).
//
// Every action runs after index.ts has checked the caller's sign in, two step sign in, platform role and the
// permission listed in PROVIDER_PERMISSIONS. The order itself lives in the database (sql/zella_number_orders.sql),
// whose functions check the admin again: an admin with telephony.manage asks, a Zella Voice owner who did not ask
// approves, and only then is the provider called, once (claim), with the answer recorded (finish). Every step is
// audited by those functions in the same transaction.
//
// Switched off until the owner adds both keys and turns on number_orders_enabled: until then every order and search
// is refused with "Not connected yet", and nothing is sent anywhere. The provider addresses can be changed with
// TELNYX_API_BASE and VAPI_API_BASE (tests point them at local fakes); only https is accepted, except for a local
// address. Keys never leave the server.

import type { SupabaseClient } from "@supabase/supabase-js";
import { START_WORDS, STOP_WORDS } from "../_shared/stopWords.ts";
import type { PlatformKit } from "./platform.ts";

type Json = Record<string, unknown>;

export const PROVIDER_PERMISSIONS: Record<string, string> = {
  provider_overview: "businesses.view",
  number_search: "telephony.manage",
  number_order_request: "telephony.manage",
  number_order_decide: "businesses.view",   // the database decides: the owner or the partner (sql/zella_number_order_approvers.sql)
  number_order_cancel: "telephony.manage",
  number_order_resolve: "businesses.view",
  provider_errors: "telephony.manage",
  test_line_find: "businesses.view",   // the database decides: the owner or the partner (sql/zella_test_line.sql)
  test_line_get: "businesses.view",
  messaging_profile_create: "telephony.manage",   // each business's own Telnyx messaging profile (owner, 14 Dec 2026)
  messaging_profile_get: "businesses.view",
  messaging_numbers_attach: "telephony.manage",
};

export const NOT_CONNECTED = "Not connected yet. Buying and releasing numbers starts once the Telnyx and Vapi keys are added and a Zella Voice owner switches number orders on.";
export const ORDERS_OFF = "Number orders are switched off. A Zella Voice owner switches them on in Platform settings (number_orders_enabled).";
// What the admin types to confirm. The server checks it too, so a script can't skip it.
export const CONFIRM_WORD: Record<string, string> = { purchase: "BUY", release: "RELEASE" };
export const PROVIDER_TIMEOUT_MS = 10_000;
export const TEST_LINE_NAME = "Zella Voice test line";
// a purchase whose business's messaging profile couldn't be checked or made (another request making it, or an error)
export const PROFILE_PENDING = "The number is bought, but this business's messaging profile wasn't checked or made just now. Open the business's Phone tab: Texting shows what's left to do.";
// a create of a business's messaging profile that Telnyx never answered: the claim is held, so nothing is made twice
export const PROFILE_LOST_CREATE = "Telnyx didn't answer in time and may still be making this business's messaging profile. Try again in 5 minutes: it finds the profile if Telnyx made it, and never makes a second one.";
export const TELNYX_NOT_CONNECTED = "Not connected yet. The Telnyx key isn't added on the server.";

// The keyword replies on a business's own profile (COM-7: every text names the business; NN-8: STOP stays STOP). HELP
// is answered by Zella Voice itself (zella_inbound_replies: a help task for the business), so Telnyx isn't given one.
// A stop rule replaces Telnyx's built-in one for its country, so it carries every reserved word (_shared/stopWords.ts).
export function keywordReplies(businessName: string) {
  const name = businessName.trim().slice(0, 40) || "This business";
  return [
    { op: "stop", keywords: STOP_WORDS, resp_text: `${name}: you're unsubscribed and won't get more texts from this number. Reply START to resubscribe.`, country_code: "US" },
    { op: "start", keywords: START_WORDS, resp_text: `${name}: you're subscribed again. Reply STOP to unsubscribe.`, country_code: "US" },
  ];
}
// A new profile's first daily spend limit, in dollars, until the plans set it (owner's 2x rule, not built yet).
const FIRST_DAILY_LIMIT = "1.00";

const DEFAULT_TELNYX = "https://api.telnyx.com/v2";
const DEFAULT_VAPI = "https://api.vapi.ai";

export type ProviderDeps = {
  env: { get(key: string): string | undefined };
  fetch: typeof fetch;
  timeoutMs?: number;
};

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

export function providerConfig(env: ProviderDeps["env"]) {
  const val = (k: string) => (env.get(k) ?? "").trim();
  return {
    telnyxKey: val("TELNYX_API_KEY"), vapiKey: val("VAPI_API_KEY"),
    telnyxBase: providerBase(env.get("TELNYX_API_BASE"), DEFAULT_TELNYX), vapiBase: providerBase(env.get("VAPI_API_BASE"), DEFAULT_VAPI),
    connectionId: val("TELNYX_CONNECTION_ID"), messagingProfileId: val("TELNYX_MESSAGING_PROFILE_ID"), vapiCredentialId: val("VAPI_TELNYX_CREDENTIAL_ID"),
  };
}

// Database refusals in words, with the status the admin gets.
const REFUSALS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role doesn't allow this.", 403],
  OWNER_REQUIRED: ["Only a Zella Voice owner can approve a number order, never the person who asked.", 403],
  SECOND_PERSON_REQUIRED: ["Someone else has to approve this: the person who asked can't approve their own order.", 403],
  // before REASON_REQUIRED: a refusal is matched by the first code its message contains, and this one contains it
  REPLACEMENT_REASON_REQUIRED: ["Say why the business's number is being replaced, in 5 to 300 characters.", 400],
  REASON_REQUIRED: ["Give a short reason (it goes in the audit log).", 400],
  KEY_REQUIRED: ["Something went wrong preparing the order. Close the dialog and try again.", 400],
  KEY_REUSED: ["Something went wrong preparing the order. Close the dialog and try again.", 409],
  INVALID_NUMBER: ["Enter the number with its country code, like +15551234567.", 400],
  INVALID_ID: ["Vapi sent an id that can't be used. Nothing was recorded.", 502],
  INVALID_KIND: ["Choose buy or release.", 400],
  BUSINESS_NOT_FOUND: ["That business wasn't found.", 404],
  BUSINESS_CLOSED: ["That business is closed. Nothing was changed.", 409],
  BUSINESS_NOT_AVAILABLE: ["That business is suspended. Nothing was changed; try again once it is back.", 409],
  ALREADY_OURS: ["Zella Voice already has this number.", 409],
  RELEASE_IN_USE: ["This number is still assigned in Zella Voice. Pause and release it on Numbers first.", 409],
  // before ORDER_OPEN: a refusal is matched by the first code its message contains, and this one contains ORDER_OPEN
  BUSINESS_MAIN_ORDER_OPEN: ["This business already has an open order for its main number. Wait for it to finish or cancel it first. An extra number is ordered with the extra phone number add-on.", 409],
  ORDER_OPEN: ["There is already an open order for this number.", 409],
  // a second main number while the business has one: only as a replacement, with its reason (owner, 15 Dec 2026)
  BUSINESS_HAS_MAIN_NUMBER: ["This business already has its own number. To buy another main number, ask again as a replacement of its number, with the reason.", 409],
  REPLACEMENT_MAIN_ONLY: ["Only the business's own main number can be replaced. Extra and location numbers are ordered as they are.", 400],
  // the plan's number allowance (plan plus add-ons), checked when asked, approved and just before buying
  PHONE_NUMBER_LIMIT_REACHED: ["This business's plan has no room for another phone number. Add the extra phone number add-on or move the business to a bigger plan, then ask again.", 409],
  NOT_FOUND: ["Order not found.", 404],
  NOT_PENDING: ["This order has already been decided.", 409],
  NOT_APPROVED: ["This order isn't approved, or is already being placed.", 409],
  NOT_PLACING: ["This order isn't being placed.", 409],
  NOT_NEEDS_CHECK: ["This order isn't waiting for a check.", 409],
  INVALID_OUTCOME: ["Choose what the provider shows: done or not done.", 400],
  PROFILE_BUSY: ["This business's messaging profile is already being made. Check again in a minute.", 409],
  NUMBER_RELEASE_OPEN: ["A release of this number is open, so it can't be assigned now.", 409],
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const mask = (n: unknown) => (typeof n === "string" && n.length > 4 ? `…${n.replace(/\D/g, "").slice(-4)}` : null);
const clip = (v: unknown, max = 300) => (typeof v === "string" ? v.slice(0, max) : v == null ? null : String(v).slice(0, max));

// What a provider said went wrong, in at most 300 characters, without echoing anything we sent.
function providerMessage(body: unknown, status: number): string {
  const b = (body && typeof body === "object" ? body : {}) as Json;
  const errs = Array.isArray(b.errors) ? b.errors as Json[] : [];
  const m = errs[0]?.detail ?? errs[0]?.title ?? b.message ?? b.error;
  return `${status}: ${clip(Array.isArray(m) ? m.join("; ") : m ?? "no details")}`;
}

class ProviderLost extends Error {}   // the request may have reached the provider, but no answer came back

export function providerHandlers(admin: SupabaseClient, fields: Json, kit: PlatformKit, userId: string, role: string | null,
  deps: ProviderDeps = { env: Deno.env, fetch: (...a) => fetch(...a) }) {
  const { text, InputError } = kit;
  const cfg = providerConfig(deps.env);
  const connected = Boolean(cfg.telnyxKey && cfg.vapiKey);

  const rpc = async (fn: string, args: Json) => {
    const { data, error } = await admin.rpc(fn, args);
    if (error) {
      const code = Object.keys(REFUSALS).find((c) => String(error.message ?? "").includes(c));
      if (code) throw new InputError(REFUSALS[code][0], REFUSALS[code][1]);
      throw error;
    }
    return data as Json;
  };

  // the saved Telnyx key's id in Vapi: the secret when set, else the one learned from the test line (sql/zella_test_line.sql)
  const vapiCredential = async (): Promise<string> => {
    if (cfg.vapiCredentialId) return cfg.vapiCredentialId;
    const { data, error } = await admin.from("platform_settings").select("value").eq("key", "vapi_telnyx_credential_id").maybeSingle();
    if (error) throw error;
    return typeof data?.value === "string" ? data.value.trim().slice(0, 100) : "";
  };
  const enabled = async () => {
    const { data, error } = await admin.from("platform_settings").select("value").eq("key", "number_orders_enabled").maybeSingle();
    if (error) throw error;
    return data?.value === true;
  };

  // Refused, and nothing sent, unless both keys are set and the owner switched orders on.
  const requireLive = async () => {
    if (!connected) throw new InputError(NOT_CONNECTED, 409);
    if (!(await enabled())) throw new InputError(ORDERS_OFF, 409);
  };

  const send = async (which: "telnyx" | "vapi", path: string, init: RequestInit = {}) => {
    const base = which === "telnyx" ? cfg.telnyxBase : cfg.vapiBase;
    const key = which === "telnyx" ? cfg.telnyxKey : cfg.vapiKey;
    let res: Response;
    try {
      res = await deps.fetch(`${base}${path}`, {
        ...init,
        headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json", Accept: "application/json" },
        signal: AbortSignal.timeout(deps.timeoutMs ?? PROVIDER_TIMEOUT_MS),
      });
    } catch (e) {
      throw new ProviderLost(`${which === "telnyx" ? "Telnyx" : "Vapi"} didn't answer (${(e as Error).name})`);
    }
    // an answer that can't be read is marked unreadable, never taken as an empty success
    let unreadable = false;
    const body = res.status === 204 ? {} : await res.json().catch(() => { unreadable = true; return {}; });
    return { ok: res.ok, status: res.status, body: body as Json, unreadable };
  };

  // With a business (the setup panel), only that business's orders, so its own open purchase never drops out behind
  // newer orders of other businesses (sql/zella_number_orders_per_business.sql). Without one (AI and phone pages), the
  // 50 newest of all, as before; the business is then not sent at all.
  const provider_overview = async () => {
    // only a business not sent at all (or null) reads every business's orders; one sent empty, as spaces or not as text
    // is refused, never read as none (CodeAnt on #832)
    const sent = fields.businessId !== undefined && fields.businessId !== null;
    const businessId = sent ? text(fields.businessId, 40) : "";
    if (sent && !UUID.test(businessId)) throw new InputError(REFUSALS.BUSINESS_NOT_FOUND[0], 400);
    const orders = await rpc("zella_number_orders_list", businessId ? { p_actor: userId, p_limit: 50, p_business: businessId } : { p_actor: userId, p_limit: 50 });
    return {
      telnyx: Boolean(cfg.telnyxKey), vapi: Boolean(cfg.vapiKey), connected, enabled: await enabled(),
      vapiImport: Boolean(await vapiCredential()), orders, you: userId, confirmWords: CONFIRM_WORD,
    };
  };

  const number_search = async () => {
    await requireLive();
    const area = text(fields.areaCode, 3);
    if (!/^[2-9]\d{2}$/.test(area)) throw new InputError("Enter a three digit US area code, like 415.");
    const q = new URLSearchParams({ "filter[country_code]": "US", "filter[national_destination_code]": area, "filter[limit]": "10" });
    q.append("filter[features][]", "voice"); q.append("filter[features][]", "sms");
    let r;
    try { r = await send("telnyx", `/available_phone_numbers?${q}`); }
    catch (e) { if (e instanceof ProviderLost) throw new InputError(e.message, 502); throw e; }
    if (!r.ok) throw new InputError(`Telnyx refused the search (${providerMessage(r.body, r.status)})`, 502);
    // only a real list of numbers is a result; anything else is "not available", never "no numbers found"
    if (r.unreadable || !Array.isArray(r.body.data)) throw new InputError("Telnyx sent an answer that can't be read. Nothing was searched; try again.", 502);
    const rows = (r.body.data as Json[]).map((n) => {
      const region = (Array.isArray(n.region_information) ? n.region_information as Json[] : []).map((x) => x.region_name).filter(Boolean).join(", ");
      const cost = (n.cost_information ?? {}) as Json;
      return { e164: clip(n.phone_number, 20), region: clip(region, 100), monthly: cost.monthly_cost ?? null, upfront: cost.upfront_cost ?? null, currency: cost.currency ?? null };
    }).filter((n) => typeof n.e164 === "string" && /^\+[1-9]\d{7,14}$/.test(n.e164));
    return { rows };
  };

  const number_order_request = async () => {
    const kind = text(fields.kind, 10);
    if (!CONFIRM_WORD[kind]) throw new InputError("Choose buy or release.");
    if (text(fields.confirm, 20) !== CONFIRM_WORD[kind]) throw new InputError(`Type ${CONFIRM_WORD[kind]} to confirm.`);
    const key = text(fields.key, 40);
    if (!UUID.test(key)) throw new InputError(REFUSALS.KEY_REQUIRED[0]);
    await requireLive();
    const order = await rpc("zella_number_order_request", {
      p_actor: userId, p_kind: kind, p_e164: text(fields.e164, 30), p_business: text(fields.businessId, 40) || null,
      p_vapi_id: kind === "release" ? text(fields.vapiPhoneNumberId, 100) || null : null, p_reason: text(fields.reason, 300), p_key: key,
      // a replacement of the business's main number (owner, 15 Dec 2026): only a real true, with its reason passed on
      // whole (a long one is refused by the database, never cut and saved); a plain purchase sends neither
      ...(fields.replacement === true ? { p_replacement: true, p_replacement_reason: text(fields.replacementReason, 1000) } : {}),
    });
    return { order };
  };

  const placePurchase = async (o: Json): Promise<[string, Json]> => {
    const body: Json = { phone_numbers: [{ phone_number: o.e164 }], customer_reference: `zella-voice-${o.id}` };
    if (cfg.connectionId) body.connection_id = cfg.connectionId;
    // never a shared messaging profile: Telnyx keeps opt-outs per profile, so a STOP to one business would block every
    // business on it (NN-8, D-293). The number goes on its own business's profile once it is assigned (below).
    const t = await send("telnyx", "/number_orders", { method: "POST", body: JSON.stringify(body) });
    if (!t.ok) return ["failed", { error: `Telnyx refused the order (${providerMessage(t.body, t.status)})` }];
    const d = (t.body.data ?? {}) as Json;
    const numberId = clip(((Array.isArray(d.phone_numbers) ? d.phone_numbers[0] : null) as Json | null)?.id, 100);
    const out: Json = { orderId: clip(d.id, 100), numberId };
    if (d.status === "failure") return ["failed", { ...out, error: "Telnyx couldn't complete the order" }];
    // only a finished order (success) is completed and added to Vapi; pending, or an answer that can't be read, waits for
    // a check (never placed again)
    if (t.unreadable || d.status !== "success") {
      return ["needs_check", { ...out, error: d.status === "pending"
        ? "Telnyx accepted the order and is still processing it. Check the Telnyx dashboard, then record the outcome."
        : "Telnyx's answer couldn't be read. Check the Telnyx dashboard, then record the outcome." }];
    }
    const credentialId = await vapiCredential();
    if (!credentialId) return ["completed", { ...out, error: "Bought at Telnyx, but not linked to the AI receptionist yet because the voice connection for Telnyx numbers isn't set up. Link the number once it is." }];
    try {
      const v = await send("vapi", "/phone-number", { method: "POST", body: JSON.stringify({ provider: "telnyx", number: o.e164, credentialId, name: `Zella Voice ${o.e164}` }) });
      if (!v.ok) return ["completed", { ...out, error: `Bought at Telnyx, but adding it to Vapi failed (${providerMessage(v.body, v.status)})` }];
      return ["completed", { ...out, vapiId: clip(v.body.id, 100) }];
    } catch (e) {
      if (e instanceof ProviderLost) return ["needs_check", { ...out, error: `Bought at Telnyx; ${e.message} when adding it. Check the Vapi dashboard.` }];
      throw e;
    }
  };

  const placeRelease = async (o: Json): Promise<[string, Json]> => {
    const e164 = String(o.e164);
    // 1. find the number at Telnyx first (the filter takes digits only) and check it is exactly the approved one
    const found = await send("telnyx", `/phone_numbers?${new URLSearchParams({ "filter[phone_number]": e164.replace(/\D/g, "") })}`);
    if (!found.ok) return ["failed", { error: `Telnyx refused the lookup (${providerMessage(found.body, found.status)}). Nothing was changed.` }];
    const match = (Array.isArray(found.body.data) ? found.body.data as Json[] : []).find((n) => n.phone_number === e164);
    const id = clip(match?.id, 100);
    if (!id) return ["failed", { error: "Telnyx has no such number on this account. Nothing was changed." }];
    // 2. the Vapi resource must be this number, and not one Zella Voice has assigned to a business, before anything is removed
    if (o.vapi_phone_number_id) {
      const vid = String(o.vapi_phone_number_id);
      const { data: assigned, error: aErr } = await admin.from("business_phone_numbers").select("id").eq("vapi_phone_number_id", vid).limit(1);
      if (aErr) throw aErr;
      if ((assigned ?? []).length) return ["failed", { error: "That Vapi number is assigned to a business in Zella Voice. Nothing was changed." }];
      const g = await send("vapi", `/phone-number/${encodeURIComponent(vid)}`);
      if (g.ok && g.body.number !== e164) return ["failed", { error: "That Vapi number isn't the number being released. Nothing was changed." }];
      if (!g.ok && g.status !== 404) return ["failed", { error: `Vapi refused the lookup (${providerMessage(g.body, g.status)}). Nothing was changed.` }];
      if (g.ok) {
        const v = await send("vapi", `/phone-number/${encodeURIComponent(vid)}`, { method: "DELETE" });
        if (!v.ok && v.status !== 404) return ["failed", { error: `Vapi refused to remove it (${providerMessage(v.body, v.status)}). Nothing changed at Telnyx.` }];
      }
    }
    const t = await send("telnyx", `/phone_numbers/${encodeURIComponent(id)}`, { method: "DELETE" });
    if (!t.ok) return ["failed", { numberId: id, error: `Telnyx refused the release (${providerMessage(t.body, t.status)})` }];
    return ["completed", { numberId: id }];
  };

  // After a purchase for a business is completed (bought at once, or recorded as bought after a check): the business
  // gets its own messaging profile and its active numbers are put on it. The number just bought is not one of them yet:
  // it is a business number once it is assigned on Numbers, and the Texting card then counts it as not on the profile
  // and offers "Put numbers on the profile". Any problem is said in the answer (numbers_pending) and never changes the
  // order's own answer (CodeAnt on #823). Callers checked the Telnyx key and the switch. null when there's no business.
  const pending = (): Json => ({ numbers_pending: true, numbers_error: PROFILE_PENDING });
  const messagingAfterPurchase = async (business: unknown): Promise<Json | null> => {
    if (typeof business !== "string" || !business) return null;
    try {
      const n = await rpc("zella_messaging_profile_numbers", { p_actor: userId, p_business: business });
      if (n.ready === true) return await attachNumbers(business);
      // no profile yet (owner, 14 Dec 2026: set up during Create Business): made now; it puts the numbers on at the
      // end, and so does a profile another request finished meanwhile (makeProfile on a ready claim)
      return await makeProfile(business);
    } catch {
      return pending();
    }
  };

  const number_order_decide = async () => {
    // index.ts checked telephony.manage; the database checks again that this is an owner who didn't ask.
    const id = kit.requireId(fields.id, "order");
    const approve = fields.approve === true;
    if (fields.approve !== true && fields.approve !== false) throw new InputError("Choose approve or reject.");
    const reason = text(fields.reason, 300);
    if (!approve) return { order: await rpc("zella_number_order_decide", { p_actor: userId, p_id: id, p_approve: false, p_reason: reason }) };
    await requireLive();
    const { data: row, error } = await admin.from("number_orders").select("e164, status, decided_by").eq("id", id).maybeSingle();
    if (error) throw error;
    if (!row) throw new InputError(REFUSALS.NOT_FOUND[0], 404);
    if (text(fields.confirm, 20) !== row.e164) throw new InputError(`Type ${row.e164} to confirm.`);
    // an order this owner already approved whose claim didn't happen (the request stopped in between) resumes at the
    // claim: it isn't approved again, and an order already placing or waiting for a check is never sent again
    if (!(row.status === "approved" && row.decided_by === userId)) {
      await rpc("zella_number_order_decide", { p_actor: userId, p_id: id, p_approve: true, p_reason: reason });
    }
    const o = await rpc("zella_number_order_claim", { p_actor: userId, p_id: id });
    let outcome: string, r: Json;
    try {
      [outcome, r] = o.kind === "purchase" ? await placePurchase(o) : await placeRelease(o);
    } catch (e) {
      if (!(e instanceof ProviderLost)) {
        await rpc("zella_number_order_finish", { p_actor: userId, p_id: id, p_outcome: "needs_check", p_order_id: null, p_number_id: null, p_vapi_id: null, p_error: "Stopped by an unexpected error. Check the provider dashboards." });
        throw e;
      }
      [outcome, r] = ["needs_check", { error: `${e.message}. It may have gone through: check the Telnyx and Vapi dashboards, then record the outcome.` }];
    }
    const order = await rpc("zella_number_order_finish", {
      p_actor: userId, p_id: id, p_outcome: outcome, p_order_id: r.orderId ?? null, p_number_id: r.numberId ?? null, p_vapi_id: r.vapiId ?? null, p_error: r.error ?? null,
    });
    const messaging = o.kind === "purchase" && outcome === "completed" ? await messagingAfterPurchase(o.business_id) : null;
    return messaging ? { order, messaging } : { order };
  };

  // an order waiting for a check is closed with what the owner saw in the provider dashboards; the order itself is never
  // sent again (only a bought number's business gets its messaging profile, below)
  const number_order_resolve = async () => {
    const outcome = text(fields.outcome, 20);
    if (outcome !== "completed" && outcome !== "failed") throw new InputError("Choose what the provider shows: done or not done.");
    const order = await rpc("zella_number_order_resolve", {
      p_actor: userId, p_id: kit.requireId(fields.id, "order"), p_outcome: outcome, p_reason: text(fields.reason, 300),
      p_number_id: text(fields.numberId, 100) || null, p_vapi_id: text(fields.vapiPhoneNumberId, 100) || null,
    });
    // a purchase recorded as bought gets its business's messaging profile, as one that finished at once does (CodeAnt
    // on #823). The database answers with the whole order, so its kind and business are read from that answer. Telnyx
    // is asked only with its key set and number orders on; otherwise the profile is said as pending
    if (order?.kind !== "purchase" || order?.status !== "completed" || outcome !== "completed") return { order };
    const live = Boolean(cfg.telnyxKey) && await enabled().catch(() => false);
    const messaging = live ? await messagingAfterPurchase(order.business_id) : (typeof order.business_id === "string" && order.business_id ? pending() : null);
    return messaging ? { order, messaging } : { order };
  };

  const number_order_cancel = async () => ({
    order: await rpc("zella_number_order_cancel", { p_actor: userId, p_id: kit.requireId(fields.id, "order"), p_reason: text(fields.reason, 300) }),
  });

  // Read only. Calls that ended with an error at Vapi, and webhook deliveries Telnyx couldn't make. Caller numbers are
  // masked; nothing is stored.
  const provider_errors = async () => {
    // providers are contacted only once an owner switched number orders on (the same switch as ordering)
    if (!(await enabled())) return { off: true, telnyx: { connected: Boolean(cfg.telnyxKey), rows: [] }, vapi: { connected: Boolean(cfg.vapiKey), rows: [] } };
    const out: Json = { telnyx: { connected: Boolean(cfg.telnyxKey), rows: [] as Json[] }, vapi: { connected: Boolean(cfg.vapiKey), rows: [] as Json[] } };
    const read = async (which: "telnyx" | "vapi", path: string, pick: (body: Json) => Json[]) => {
      try {
        const r = await send(which, path);
        (out[which] as Json).rows = r.ok ? pick(r.body).slice(0, 50) : [];
        if (!r.ok) (out[which] as Json).error = providerMessage(r.body, r.status);
      } catch (e) {
        if (!(e instanceof ProviderLost)) throw e;
        (out[which] as Json).error = e.message;
      }
    };
    await Promise.all([
      cfg.vapiKey ? read("vapi", "/call?limit=100", (b) => (Array.isArray(b) ? b as Json[] : [])
        .filter((c) => /error|fail|pipeline/i.test(String(c.endedReason ?? "")))
        .map((c) => ({ at: c.endedAt ?? c.createdAt ?? null, code: clip(c.endedReason, 120), ref: clip(c.id, 100), number: mask((c.customer as Json | undefined)?.number) }))) : null,
      cfg.telnyxKey ? read("telnyx", `/webhook_deliveries?${new URLSearchParams({ "filter[status][eq]": "failed", "page[size]": "25" })}`, (b) => (Array.isArray(b.data) ? b.data as Json[] : [])
        .map((d) => ({ at: d.finished_at ?? d.started_at ?? null, code: clip(((d.webhook ?? {}) as Json).event_type, 120),
          detail: clip(((Array.isArray(d.errors) ? d.errors[0] : null) as Json | null)?.title, 200), ref: clip(d.id, 100) }))) : null,
    ]);
    return out;
  };

  // ---- Zella Voice's own setup test line (owner, 14 Dec 2026): the number imported in Vapi as "Zella Voice test line".
  // Found by that exact name; recorded with the saved Telnyx key's id Vapi keeps on it, so numbers bought later are added
  // to Vapi without anyone copying an id. The database checks the owner or the partner.
  const test_line_find = async () => {
    if (!cfg.vapiKey) throw new InputError("Not connected yet. The Vapi key isn't added on the server.", 409);
    let r;
    try { r = await send("vapi", "/phone-number?limit=100"); }
    catch (e) { if (e instanceof ProviderLost) throw new InputError(`${e.message}. Nothing was recorded; try again.`, 502); throw e; }
    if (!r.ok || r.unreadable || !Array.isArray(r.body)) throw new InputError(`Vapi didn't list its phone numbers (${providerMessage(r.body as Json, r.status)}). Nothing was recorded.`, 502);
    const lines = (r.body as unknown as Json[]).filter((n) => n.provider === "telnyx" && n.name === TEST_LINE_NAME);
    if (lines.length !== 1) {
      throw new InputError(lines.length ? `Vapi has ${lines.length} numbers named ${TEST_LINE_NAME}. Rename the extra ones in Vapi, then try again.`
        : `Vapi has no Telnyx number named ${TEST_LINE_NAME}. Import the test line in Vapi with that label, then try again.`, 409);
    }
    const line = lines[0];
    const { data, error } = await admin.rpc("zella_test_line_record", { p_actor: userId, p_e164: clip(line.number, 20), p_vapi_phone_number_id: clip(line.id, 100), p_credential_id: clip(line.credentialId, 100) });
    if (error) {
      const m = String(error.message ?? "");
      if (m.includes("OWNER_REQUIRED")) throw new InputError("Only a Zella Voice owner can record the test line.", 403);
      if (m.includes("NUMBER_IN_USE")) throw new InputError(`${clip(line.number, 20)} belongs to a business, so it can't be the test line. Nothing was recorded.`, 409);
      if (m.includes("INVALID_NUMBER")) throw new InputError("The test line in Vapi isn't a US number. Nothing was recorded.", 409);
      if (m.includes("INVALID_ID")) throw new InputError(REFUSALS.INVALID_ID[0], 502);
      throw error;
    }
    return data as Json;
  };
  const test_line_get = async () => (await rpc("zella_test_line_get", { p_actor: userId })) ?? { e164: null };
  // ---- each business's own messaging profile: a STOP to one business never blocks another (Telnyx keeps opt-outs per
  // profile). Claim in the database, make or finish it at Telnyx, record ready or failed. A profile already made is
  // finished, never made twice; a lost answer is failed with what to check, never retried here.
  // a real UUID, never any 36 hex digits and hyphens, so a malformed id is refused here in words (CodeAnt on #823)
  const BUSINESS_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  const messaging_profile_create = async () => {
    const business = text(fields.businessId, 40);
    if (!BUSINESS_ID.test(business)) throw new InputError("Choose a business first.");
    if (!cfg.telnyxKey) throw new InputError(TELNYX_NOT_CONNECTED, 409);
    if (!(await enabled())) throw new InputError(ORDERS_OFF, 409);
    return await makeProfile(business);
  };
  // The STOP and START replies on a profile, made or corrected: a missing one is added, one whose words or reply differ is
  // replaced in place (PUT, never deleted first, so there is no moment without an opt out), a right one is left alone.
  // null when both are right; otherwise what went wrong, in words.
  // https://developers.telnyx.com/api-reference/opt-out-management/update-auto-response-setting
  const syncReplies = async (profile: string, businessName: string): Promise<string | null> => {
    const path = `/messaging_profiles/${encodeURIComponent(profile)}/autoresp_configs`;
    const have = await send("telnyx", path);
    // a list Telnyx can't give back is never read as empty (that would add the STOP reply a second time)
    if (!have.ok || have.unreadable || !Array.isArray(have.body.data)) {
      return `Telnyx couldn't list this profile's replies (${providerMessage(have.body, have.status)}), so none were changed. Try again.`;
    }
    const words = (v: unknown) => (Array.isArray(v) ? v : []).map((k) => String(k).trim().toUpperCase()).sort().join("|");
    for (const reply of keywordReplies(businessName)) {
      const mine = (have.body.data as Json[]).filter((x) => x.op === reply.op && x.country_code === reply.country_code);
      if (mine.some((x) => words(x.keywords) === words(reply.keywords) && String(x.resp_text ?? "").trim() === reply.resp_text)) continue;
      const id = clip(mine[0]?.id, 100);
      if (mine.length && !id) return `Telnyx listed the ${reply.op.toUpperCase()} reply without its id, so it wasn't updated. Try again.`;
      const r = await send("telnyx", id ? `${path}/${encodeURIComponent(id)}` : path, { method: id ? "PUT" : "POST", body: JSON.stringify(reply) });
      if (!r.ok || r.unreadable) return `Telnyx refused the ${reply.op.toUpperCase()} reply (${providerMessage(r.body, r.status)})`;
    }
    return null;
  };
  // the business's own profile, made (or finished) at Telnyx, then its numbers put on it; callers checked the key and switch
  const makeProfile = async (business: string): Promise<Json> => {
    const c = await rpc("zella_messaging_profile_claim", { p_actor: userId, p_business: business });
    // ready already, maybe finished by another request after this one's caller read it as not ready: never made
    // again, but the business's numbers not on it yet are still put on it (only what's missing is sent; CodeAnt on #823)
    if (c.state === "ready") return { status: "ready", ...(await numbersOnto(business)) };
    let profile = clip(c.profile_id, 100);
    const finish = (outcome: "ready" | "failed", error: string | null) => rpc("zella_messaging_profile_finish", {
      p_actor: userId, p_business: business, p_claim: c.claim, p_outcome: outcome, p_profile_id: profile, p_error: error });
    try {
      // the name carries the whole business id (two businesses may share a name, and the first characters of an id can
      // repeat), so a profile Telnyx made but whose answer was lost is found again by its exact name and finished, never
      // made a second time, and never another business's profile (CodeAnt on #823)
      const name = `Zella Voice: ${String(c.business_name ?? "").slice(0, 60)} (${business})`;
      if (!profile) {
        const found = await send("telnyx", `/messaging_profiles?${new URLSearchParams({ "filter[name][eq]": name })}`);
        if (!found.ok || found.unreadable || !Array.isArray(found.body.data)) {
          return await finish("failed", `Telnyx couldn't check whether this business's profile exists yet (${providerMessage(found.body, found.status)}), so nothing was made. Try again.`);
        }
        const same = (found.body.data as Json[]).filter((x) => x.name === name);
        if (same.length > 1) return await finish("failed", `Telnyx has ${same.length} profiles named ${name}. Remove the extra one at Telnyx, then try again.`);
        profile = clip(same[0]?.id, 100);
      }
      if (!profile) {
        let r: Awaited<ReturnType<typeof send>>;
        try {
          r = await send("telnyx", "/messaging_profiles", { method: "POST", body: JSON.stringify({
            name, enabled: true, whitelisted_destinations: ["US"],
            webhook_api_version: "2", number_pool_settings: null, url_shortener_settings: null, mobile_only: false,
            smart_encoding: false, mms_fall_back_to_sms: false, mms_transcoding: false,
            daily_spend_limit_enabled: true, daily_spend_limit: FIRST_DAILY_LIMIT }) });
        } catch (e) {
          // a create Telnyx never answered may still be going through, so a retry straight away could find no profile
          // by name and make a second one. The claim is not finished: the database holds it for 5 minutes (PROFILE_BUSY),
          // then the retry finds the profile by its exact name (CodeAnt on #823)
          if (!(e instanceof ProviderLost)) throw e;
          return { status: "creating", error: PROFILE_LOST_CREATE };
        }
        if (!r.ok || r.unreadable) return await finish("failed", `Telnyx refused the profile (${providerMessage(r.body, r.status)})`);
        profile = clip((r.body.data as Json | undefined)?.id, 100);
        if (!profile) return await finish("failed", "Telnyx made no profile id. Check the Telnyx portal, then try again.");
      }
      const wrong = await syncReplies(profile, String(c.business_name ?? ""));
      if (wrong) return await finish("failed", wrong);
      const done = await finish("ready", null);
      return { ...done, ...(await numbersOnto(business, true)) };
    } catch (e) {
      if (!(e instanceof ProviderLost)) throw e;
      return await finish("failed", `${e.message}. Try again: it finds the profile if Telnyx made it, and never makes a second one.`);
    }
  };
  // the profile is ready either way; putting numbers on it can be tried again from the Texting card
  const numbersOnto = async (business: string, checked = false): Promise<Json> => {
    try { return await attachNumbers(business, checked); } catch { return { numbers_error: "The profile is made, but its numbers weren't put on it yet. Try Put numbers on the profile." }; }
  };
  // The business's own active numbers onto its ready profile at Telnyx: found by number (digits only, exact match), then
  // put on the profile. Only what Telnyx put on is recorded; a number Telnyx doesn't have is named, never guessed.
  // checked: the profile's STOP and START replies were made right just now. Otherwise they are checked first (a profile
  // made before a word was added is corrected here), and no number is put on a profile whose replies aren't right (NN-8).
  const repliesError = async (business: string, profile: string): Promise<string | null> => {
    const { data, error } = await admin.from("businesses").select("name").eq("id", business).maybeSingle();
    if (error || !data?.name) return "The business's name couldn't be read. Try again.";
    try { return await syncReplies(profile, String(data.name)); } catch (e) {
      if (!(e instanceof ProviderLost)) throw e;
      return `${e.message}. Try again.`;
    }
  };
  const attachNumbers = async (business: string, checked = false): Promise<Json> => {
    const n = await rpc("zella_messaging_profile_numbers", { p_actor: userId, p_business: business });
    if (n.ready !== true) throw new InputError("Make this business's messaging profile first.", 409);
    const wrong = checked ? null : await repliesError(business, String(n.profile_id ?? ""));
    if (wrong) return { numbers_error: `The profile's STOP and START replies weren't checked or corrected, so no number was put on it. ${wrong}` };
    const wanted = (Array.isArray(n.to_attach) ? n.to_attach as string[] : []).filter((e) => /^\+[1-9]\d{7,14}$/.test(e));
    if (!wanted.length) return {};
    const on: string[] = [], notFound: string[] = [], refused: string[] = [], unchecked: string[] = [], gone: string[] = [];
    // still this business's own active number, read again just before it is put on: one that moved, was paused or was
    // released after the list was read is never put on this profile (CodeAnt on #823). The record step below checks
    // again with the rows held; this narrows what a slow request can put back on a former business's profile
    const stillOurs = async (e164: string): Promise<boolean | null> => {
      const { data, error } = await admin.from("business_phone_numbers").select("id").eq("business_id", business).eq("e164", e164).eq("status", "active").limit(1);
      return error ? null : (data ?? []).length > 0;
    };
    for (const e164 of wanted) {
      try {
        const found = await send("telnyx", `/phone_numbers?${new URLSearchParams({ "filter[phone_number]": e164.replace(/\D/g, "") })}`);
        // a lookup Telnyx refused or answered unreadably says nothing about the number: named as not checked, never
        // as missing (CodeAnt on #823)
        if (!found.ok || found.unreadable || !Array.isArray(found.body.data)) { unchecked.push(e164); continue; }
        const id = clip((found.body.data as Json[]).find((x) => x.phone_number === e164)?.id, 100);
        if (!id) { notFound.push(e164); continue; }
        const ours = await stillOurs(e164);
        if (ours === null) { unchecked.push(e164); continue; }
        if (!ours) { gone.push(e164); continue; }
        const r = await send("telnyx", `/phone_numbers/${encodeURIComponent(id)}/messaging`, { method: "PATCH", body: JSON.stringify({ messaging_profile_id: n.profile_id }) });
        (r.ok ? on : refused).push(e164);
      } catch (e) {
        if (!(e instanceof ProviderLost)) throw e;
        refused.push(e164);
      }
    }
    const rec = on.length ? await rpc("zella_messaging_profile_attached", { p_actor: userId, p_business: business, p_numbers: on }) : {};
    // a number that left the business meanwhile (moved, paused or released) is named: one found gone just before it
    // was put on was skipped; one that left while Telnyx put it on is not recorded (zella_messaging_profile_attached),
    // since at Telnyx it now sits on this business's profile
    const left = [...gone, ...(Array.isArray(rec.numbers_left_out) ? rec.numbers_left_out as string[] : [])];
    return { ...(typeof rec.numbers_on_profile === "number" ? { numbers_on_profile: rec.numbers_on_profile } : {}),
      ...(left.length ? { numbers_left_business: left } : {}), ...(notFound.length ? { numbers_not_found: notFound } : {}), ...(refused.length ? { numbers_refused: refused } : {}), ...(unchecked.length ? { numbers_unchecked: unchecked } : {}) };
  };
  const messaging_numbers_attach = async () => {
    const business = text(fields.businessId, 40);
    if (!BUSINESS_ID.test(business)) throw new InputError("Choose a business first.");
    if (!cfg.telnyxKey) throw new InputError(TELNYX_NOT_CONNECTED, 409);
    if (!(await enabled())) throw new InputError(ORDERS_OFF, 409);
    return await attachNumbers(business);
  };
  const messaging_profile_get = async () => {
    const business = text(fields.businessId, 40);
    if (!BUSINESS_ID.test(business)) throw new InputError("Choose a business first.");
    const p = (await rpc("zella_messaging_profile_get", { p_actor: userId, p_business: business })) ?? { status: "none" };
    // whether anything can be done now, as booleans only (never the key): the Texting card offers no action the
    // server would refuse (CodeAnt on #823)
    return { ...p, telnyx_connected: Boolean(cfg.telnyxKey), orders_on: await enabled() };
  };

  const handlers: Record<string, () => Promise<unknown>> = {
    test_line_find, test_line_get,
    provider_overview, number_search, number_order_request, number_order_decide, number_order_cancel, number_order_resolve, provider_errors,
    messaging_profile_create, messaging_profile_get, messaging_numbers_attach,
  };
  // Every order step is audited by its database function, in the same transaction, so nothing is added here.
  const audited: Record<string, (r: Json) => Json> = {};
  return { handlers, audited };
}
