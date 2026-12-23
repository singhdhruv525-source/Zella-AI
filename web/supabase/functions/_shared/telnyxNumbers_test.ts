// The one purchase path (owner-provision-business and signup-number-worker both use it): never two orders for one
// purchase, though Telnyx has no idempotency key on POST /number_orders. Fake Telnyx and fake database (telnyxTestKit.ts).
import { assert, assertEquals } from "jsr:@std/assert@1";
import { checkPurchases, makeSend, placePurchase, providerConfig, searchAvailable } from "./telnyxNumbers.ts";
import { fakeAttempts, fakeTelnyx } from "./telnyxTestKit.ts";

const cfg = providerConfig({ get: (k: string) => ({ TELNYX_API_KEY: "test", VAPI_API_KEY: "test" } as Record<string, string>)[k] });
const ORDER = { id: "o1", e164: "+17375550101" };
const minutes = (n: number) => n * 60;
type Kit = { t: ReturnType<typeof fakeTelnyx>; db: ReturnType<typeof fakeAttempts> };
const start = (o: Parameters<typeof fakeTelnyx>[0]): Kit => ({ t: fakeTelnyx(o), db: fakeAttempts(ORDER) });
const buy = ({ t, db }: Kit) => placePurchase(t.send, cfg, "cred", db.st.order, db.rpc);
const check = ({ t, db }: Kit) => checkPurchases(t.send, cfg, () => Promise.resolve("cred"), db.rpc);
const later = async (k: Kit, upTo: number, step = 1) => { for (let m = 0; m < upTo && k.db.st.order.status === "placing"; m += step) { k.db.st.now += minutes(step); await check(k); } };

Deno.test("the answer comes back: recorded first, one POST with our reference and no idempotency header", async () => {
  const k = start({});
  const r = await buy(k);
  assertEquals(r?.[0], "completed");
  assertEquals([r?.[1].orderId, r?.[1].numberId, r?.[1].vapiId], ["ord-1", "num-1", "vapi-1"]);
  assertEquals(k.t.bodies, [{ phone_numbers: [{ phone_number: "+17375550101" }], customer_reference: "zella-voice-o1" }]);
  assertEquals(k.db.calls[0], ["zella_number_order_attempt_start", { p_order: "o1" }]);
  // the headers really sent
  const headers: Headers[] = [];
  const send = makeSend(cfg, (_u, init) => { headers.push(new Headers(init?.headers)); return Promise.resolve(Response.json({ data: {} })); });
  await send("telnyx", "/number_orders", { method: "POST", body: "{}" });
  assertEquals([...headers[0].keys()].filter((h) => h.includes("idempot")), []);
});
Deno.test("the attempt can't be recorded: nothing is sent", async () => {
  const k = start({});
  const r = await placePurchase(k.t.send, cfg, "cred", k.db.st.order, () => Promise.reject(new Error("down")));
  assertEquals([r?.[0], k.t.posted()], ["failed", 0]);
  assert(String(r?.[1].error).includes("Nothing was sent"));
});
Deno.test("the POST times out but the order exists: adopted, exactly one order", async () => {
  const k = start({ posts: ["made_then_lost"] });
  assertEquals(await buy(k), null);
  assertEquals(k.db.st.order.status, "placing");
  await later(k, 5);
  assertEquals([k.db.st.order.status, k.db.st.order.provider_order_id, k.db.st.order.provider_number_id, k.db.st.order.vapi_phone_number_id], ["completed", "ord-1", "num-1", "vapi-1"]);
  assertEquals([k.t.orders.length, k.t.posted(), k.db.st.alerts], [1, 1, 0]);
});
Deno.test("the order appears only on a later check: still one order", async () => {
  const k = start({ posts: ["made_then_lost"], hiddenFor: 3 });
  await buy(k); await later(k, 60);
  assertEquals([k.db.st.order.status, k.t.orders.length, k.t.posted()], ["completed", 1, 1]);
});
Deno.test("a server error, a conflict or a limit is unknown too, never sent again blindly", async () => {
  for (const status of [500, 502, 503, 504, 409, 408, 429]) {
    const k = start({ posts: [{ status, code: "10007", made: true }] });
    assertEquals(await buy(k), null, String(status));
    await later(k, 5);
    assertEquals([k.db.st.order.status, k.t.orders.length], ["completed", 1], String(status));
  }
});
Deno.test("the caller crashes between the POST and saving: the next check adopts the order", async () => {
  const k = start({ crash: () => { throw new Error("the process died"); } });
  // a real crash saves nothing: whatever the dying process would still have written is dropped
  await placePurchase(k.t.send, cfg, "cred", k.db.st.order, (fn, a) => fn === "zella_number_order_attempt_start" ? k.db.rpc(fn, a) : Promise.reject(new Error("dead"))).catch(() => null);
  assertEquals([k.db.st.order.status, k.t.orders.length], ["placing", 1]);
  await later(k, 5);
  assertEquals([k.db.st.order.status, k.t.orders.length, k.t.posted()], ["completed", 1, 1]);
});
Deno.test("two callers during an unresolved attempt: one POST, one check at a time", async () => {
  const k = start({ posts: ["made_then_lost"] });
  await Promise.all([buy(k), buy(k)]);
  assertEquals(k.t.posted(), 1);
  k.db.st.now += minutes(3);
  await Promise.all([check(k), check(k)]);
  assertEquals([k.db.st.order.status, k.t.orders.length, k.t.posted(), k.t.vapiNumbers.length], ["completed", 1, 1, 1]);
});
Deno.test("the lookup fails, isn't answered or ignores our filter: no second order, one alert, left to a person", async () => {
  for (const lookup of ["fails", "lost", "ignores_filter"] as const) {
    const k = start({ posts: ["lost"], lookup });
    await buy(k); await later(k, 240, 5);
    assertEquals([k.db.st.order.status, k.t.posted(), k.db.st.alerts], ["needs_check", 1, 1], lookup);
  }
});
Deno.test("confirmed absent only after 30 minutes of clean checks: then exactly one new order", async () => {
  const k = start({ posts: ["lost", "ok"] });
  await buy(k); await later(k, 25);
  assertEquals([k.t.posted(), k.db.st.order.status], [1, "placing"]);
  await later(k, 60);
  assertEquals([k.db.st.order.status, k.t.orders.length, k.t.posted(), k.db.st.alerts], ["completed", 1, 2, 0]);
  assertEquals(k.t.bodies[1], k.t.bodies[0]);   // the same number and reference
});
Deno.test("the new order is lost too: checked again, never a third POST, one alert", async () => {
  const k = start({ posts: ["lost", "lost"] });
  await buy(k); await later(k, 300);
  assertEquals([k.db.st.order.status, k.t.posted(), k.db.st.alerts], ["needs_check", 2, 1]);
});
Deno.test("pending is asynchronous, not a failure: it is followed until success or failure", async () => {
  const k = start({ posts: ["pending"] });
  assertEquals(await buy(k), null);
  await later(k, 10); assertEquals(k.db.st.order.status, "placing");
  k.t.orders[0].status = "success"; await later(k, 10);
  assertEquals([k.db.st.order.status, k.t.posted()], ["completed", 1]);
  const f = start({ posts: ["pending"] });
  await buy(f); f.t.orders[0].status = "cancelled"; await later(f, 10);
  assertEquals([f.db.st.order.status, f.t.posted()], ["failed", 1]);
});
Deno.test("the number is on the account: ours by reference is adopted, otherwise a person looks; never bought again", async () => {
  const a = start({ posts: ["lost"], account: [{ id: "129", phone_number: "+17375550101", status: "active", customer_reference: "zella-voice-o1" }] });
  await buy(a); await later(a, 10);
  assertEquals([a.db.st.order.status, a.db.st.order.provider_number_id, a.t.posted()], ["completed", "129", 1]);
  const b = start({ posts: ["lost"], account: [{ id: "129", phone_number: "+17375550101", status: "active", customer_reference: null }] });
  await buy(b); await later(b, 10);
  assertEquals([b.db.st.order.status, b.t.posted(), b.db.st.alerts], ["needs_check", 1, 1]);
});
Deno.test("two live orders with our reference: a person looks, nothing is bought", async () => {
  const k = start({ posts: ["made_then_lost"] });
  await buy(k); k.t.orders.push({ ...k.t.orders[0], id: "ord-x" }); await later(k, 5);
  assertEquals([k.db.st.order.status, k.t.posted(), k.db.st.alerts], ["needs_check", 1, 1]);
});
Deno.test("a clear refusal is final: a taken number says so, other refusals say why", async () => {
  const taken = start({ posts: [{ status: 422, code: "85001", detail: "The numbers you are trying to order are no longer available for purchase." }] });
  const r = await buy(taken);
  assertEquals([r?.[0], taken.t.posted()], ["failed", 1]);
  assert(String(r?.[1].error).startsWith("This number was taken before it could be bought"));
  const funds = await buy(start({ posts: [{ status: 403, code: "20100", detail: "You do not have enough funds to perform this action." }] }));
  assertEquals(funds?.[0], "failed"); assert(String(funds?.[1].error).includes("enough funds"));
});
Deno.test("an adopted number already in Vapi is linked, never added twice", async () => {
  const k = start({ posts: ["made_then_lost"] });
  await buy(k); k.t.vapiNumbers.push({ id: "vapi-old", number: "+17375550101" }); await later(k, 5);
  assertEquals([k.db.st.order.vapi_phone_number_id, k.t.vapiNumbers.length], ["vapi-old", 1]);
});
Deno.test("the search asks as Telnyx documents it: US, local, voice and SMS, exact matches only", async () => {
  let path = "";
  const row = (e164: string, over = {}) => ({ record_type: "available_phone_number", phone_number: e164, best_effort: false, region_information: [{ region_type: "state", region_name: "Texas" }],
    cost_information: { upfront_cost: "1.00", monthly_cost: "1.00", currency: "USD" }, features: [{ name: "sms" }, { name: "voice" }], ...over });
  const r = await searchAvailable((_w, p) => { path = p; return Promise.resolve({ ok: true, status: 200, unreadable: false,
    body: { data: [row("+17375550101"), row("+17375550102", { best_effort: true }), row("+17375550103", { features: [{ name: "voice" }] })] } }); }, { areaCode: "737", limit: 5 });
  const q = new URLSearchParams(path.split("?")[1]);
  assertEquals([q.get("filter[country_code]"), q.get("filter[phone_number_type]"), q.get("filter[national_destination_code]"), q.getAll("filter[features][]"), q.get("filter[best_effort]"), q.get("filter[limit]")],
    ["US", "local", "737", ["voice", "sms"], "false", "5"]);
  assertEquals(r.kind === "rows" && r.rows.map((x) => [x.e164, x.state]), [["+17375550101", "TX"]]);
});
