// The signup number worker (D-356) with a fake Telnyx and a fake database: no provider and no database is reached.
// Covers: found in the area code; the fallback to the city then the state; none anywhere; a refused, unreadable or
// timed out search (an error, never "none"); the order refused by the database (an error, tried again); placing an
// approved order once and recording the answer; the secret check and the off switch (503).
import { assert, assertEquals } from "jsr:@std/assert@1";
import { handle, runOnce, searchOne, type Search } from "./index.ts";
import { ProviderLost, providerConfig, type Send } from "../_shared/telnyxNumbers.ts";

type Json = Record<string, unknown>;
const env = (o: Record<string, string>) => ({ get: (k: string) => o[k] });
const cfg = providerConfig(env({ TELNYX_API_KEY: "test", VAPI_API_KEY: "test" }));
const row = (e164: string, state = "TX") => ({ phone_number: e164, region_information: [{ region_type: "state", region_name: state }, { region_type: "rate_center", region_name: "AUSTIN" }] });
const S: Search = { job: "j1", token: "t1", area_code: "737", city: "Austin", state: "TX" };

// a fake Telnyx: answers the search by its filters, records every path
function fakeTelnyx(answer: (q: URLSearchParams) => { status?: number; body?: unknown; lost?: boolean }) {
  const calls: string[] = [];
  const send: Send = async (which, path, init) => {
    calls.push(`${which} ${init?.method ?? "GET"} ${path.split("?")[0]}`);
    const q = new URLSearchParams(path.split("?")[1] ?? "");
    if (path.startsWith("/available_phone_numbers")) {
      const a = answer(q);
      if (a.lost) throw new ProviderLost("Telnyx didn't answer (TimeoutError)");
      return { ok: (a.status ?? 200) < 300, status: a.status ?? 200, body: (a.body ?? { data: [] }) as Json, unreadable: false };
    }
    if (path === "/number_orders") return { ok: true, status: 200, body: { data: { id: "ord-1", status: "success", phone_numbers: [{ id: "num-1" }] } }, unreadable: false };
    if (path === "/phone-number") return { ok: true, status: 201, body: { id: "vapi-1" }, unreadable: false };
    return { ok: false, status: 404, body: {}, unreadable: false };
  };
  return { send, calls };
}

Deno.test("a number in the chosen area code is taken first", async () => {
  const t = fakeTelnyx((q) => q.get("filter[national_destination_code]") === "737" ? { body: { data: [row("+17375550101")] } } : { body: { data: [] } });
  const r = await searchOne(t.send, S);
  assertEquals(r.found, { e164: "+17375550101", rule: "area_code", region: undefined });
  assertEquals(t.calls.length, 1);
});

Deno.test("none in the area code: the city in the state, then the state", async () => {
  const t = fakeTelnyx((q) => q.get("filter[administrative_area]") === "TX" && !q.get("filter[locality]") ? { body: { data: [row("+15125550177")] } } : { body: { data: [] } });
  const r = await searchOne(t.send, S);
  assertEquals(r.found, { e164: "+15125550177", rule: "same_state", region: "TX" });
  assertEquals(t.calls.length, 3);
});

Deno.test("a number Telnyx places in another state is never taken", async () => {
  const t = fakeTelnyx((q) => q.get("filter[administrative_area]") ? { body: { data: [row("+13105550100", "CA")] } } : { body: { data: [] } });
  const r = await searchOne(t.send, S);
  assertEquals(r.none, ["737", "Austin, TX", "TX"]);
});

Deno.test("nothing anywhere: none, with what was tried", async () => {
  const t = fakeTelnyx(() => ({ body: { data: [] } }));
  assertEquals((await searchOne(t.send, S)).none, ["737", "Austin, TX", "TX"]);
});

Deno.test("a refused, unreadable or timed out search is an error, never none", async () => {
  assert((await searchOne(fakeTelnyx(() => ({ status: 429, body: { errors: [{ detail: "Too many requests" }] } })).send, S)).error?.includes("refused"));
  assert((await searchOne(fakeTelnyx(() => ({ body: { data: "x" } })).send, S)).error?.includes("can't be read"));
  assert((await searchOne(fakeTelnyx(() => ({ lost: true })).send, S)).error?.includes("didn't answer"));
});

function fakeDb(o: { searches?: Search[]; orders?: { job: string; order: Json }[]; refuse?: string }) {
  const calls: [string, Json][] = [];
  const rpc = async (fn: string, args: Json) => {
    calls.push([fn, args]);
    if (fn === "zella_signup_number_claim") return o.searches ?? [];
    if (fn === "zella_signup_number_place_claim") return o.orders ?? [];
    if (fn === "zella_signup_number_found" && o.refuse) throw new Error(`rpc failed (400): ${o.refuse}`);
    return {};
  };
  return { rpc, calls };
}

Deno.test("the worker tells the database what it found, found nothing, or couldn't search", async () => {
  const db = fakeDb({ searches: [S, { ...S, job: "j2", token: "t2" }, { ...S, job: "j3", token: "t3", area_code: null, state: "" }] });
  const t = fakeTelnyx((q) => q.get("filter[national_destination_code]") === "737" ? { body: { data: [row("+17375550101")] } } : { body: { data: [] } });
  const out = await runOnce({ rpc: db.rpc, send: t.send, cfg, vapiCredential: async () => "" });
  assertEquals(out, { searched: 3, found: 2, none: 0, errors: 1, placed: 0 });
  assertEquals(db.calls.filter(([f]) => f === "zella_signup_number_found").map(([, a]) => [a.p_job, a.p_e164, a.p_rule]), [["j1", "+17375550101", "area_code"], ["j2", "+17375550101", "area_code"]]);
  assertEquals(db.calls.find(([f]) => f === "zella_signup_number_error")?.[1].p_job, "j3");
});

Deno.test("an order the database refuses is a search that didn't work (tried again later)", async () => {
  const db = fakeDb({ searches: [S], refuse: "PHONE_NUMBER_LIMIT_REACHED" });
  const t = fakeTelnyx(() => ({ body: { data: [row("+17375550101")] } }));
  const out = await runOnce({ rpc: db.rpc, send: t.send, cfg, vapiCredential: async () => "" });
  assertEquals(out.errors, 1);
  assert(String(db.calls.find(([f]) => f === "zella_signup_number_error")?.[1].p_error).includes("PHONE_NUMBER_LIMIT_REACHED"));
});

Deno.test("an approved order is bought once with the Numbers page's code and the answer recorded", async () => {
  const db = fakeDb({ orders: [{ job: "j1", order: { id: "o1", e164: "+17375550101" } }] });
  const t = fakeTelnyx(() => ({}));
  const out = await runOnce({ rpc: db.rpc, send: t.send, cfg, vapiCredential: async () => "cred-1" });
  assertEquals(out.placed, 1);
  assertEquals(t.calls, ["telnyx POST /number_orders", "vapi POST /phone-number"]);
  const fin = db.calls.find(([f]) => f === "zella_signup_number_place_finish")?.[1];
  assertEquals([fin?.p_order, fin?.p_outcome, fin?.p_order_id, fin?.p_number_id, fin?.p_vapi_id], ["o1", "completed", "ord-1", "num-1", "vapi-1"]);
});

Deno.test("off until configured, and only with the database's secret", async () => {
  const req = () => new Request("http://x/", { method: "POST", headers: { "x-zella-secret": "s".repeat(40) } });
  assertEquals((await handle(req(), env({}))).status, 503);
  const fetchNo: typeof fetch = async () => new Response("false", { status: 200 });
  const on = env({ ZELLA_SERVER_SECRET_KEY: "k", SUPABASE_URL: "http://127.0.0.1:1", TELNYX_API_KEY: "t" });
  assertEquals((await handle(req(), on, fetchNo)).status, 401);
  assertEquals((await handle(new Request("http://x/", { method: "GET" }), on, fetchNo)).status, 405);
});
