// The real endpoint with its real adapters, against a local fake: one server on 127.0.0.1 answers both the database's
// REST calls (/rest/v1/rpc/...) and Vapi's API (/vapi/assistant..., through VAPI_API_BASE, the pattern
// owner-provision-business/providers_test.ts uses). Nothing reaches the real Vapi or a real database.
import { assertEquals, assert } from "jsr:@std/assert@1";
import { handle } from "./logic.ts";
import { providerBase, DEFAULT_VAPI } from "./vapi.ts";
import { FakeVapi, TEST_KEY } from "./fake_vapi_testlib.ts";

const A = "7e000000-0000-4000-8000-00000000000a", ROW = "11111111-1111-4111-8111-111111111111", CLAIM = "22222222-2222-4222-8222-222222222222";
const SERVER = "server-key-for-tests-0123456789";

Deno.test("VAPI_API_BASE: only https, or plain http on this machine; anything else is the real default", () => {
  assertEquals(providerBase("http://127.0.0.1:9/vapi/"), "http://127.0.0.1:9/vapi");
  assertEquals(providerBase("https://vapi.example/"), "https://vapi.example");
  for (const bad of ["http://vapi.example", "ftp://x", "not a url", "", undefined]) assertEquals(providerBase(bad), DEFAULT_VAPI);
});

Deno.test("POST {} through the real adapters: claim, go, create at the local fake Vapi, result recorded", async () => {
  const vapi = new FakeVapi(); const rpcs: { fn: string; body: Record<string, unknown>; auth: string | null }[] = [];
  const payload = { name: "Business A receptionist", metadata: { zella_business_id: A, zella_row_id: ROW, zella_create_key: CLAIM } };
  const ac = new AbortController();
  const srv = Deno.serve({ hostname: "127.0.0.1", port: 0, signal: ac.signal, onListen: () => {} }, async (req) => {
    const u = new URL(req.url);
    if (u.pathname.startsWith("/rest/v1/rpc/")) {
      const fn = u.pathname.slice("/rest/v1/rpc/".length); const body = await req.json();
      rpcs.push({ fn, body, auth: req.headers.get("authorization") });
      if (fn === "zella_assistant_sync_claim") return Response.json([{ row_id: ROW, business_id: A, operation: "create", claim_token: CLAIM, create_key: CLAIM, payload }]);
      if (fn === "zella_assistant_sync_dispatch") return Response.json({ decision: "go" });
      return Response.json({ recorded: true });
    }
    if (u.pathname.startsWith("/vapi/")) return vapi.handle(new Request(req.url.replace("/vapi/", "/"), { method: req.method, headers: req.headers, body: req.body }));
    return new Response("no", { status: 404 });
  });
  try {
    const base = `http://127.0.0.1:${srv.addr.port}`;
    Deno.env.set("SUPABASE_URL", base); Deno.env.set("ZELLA_SERVER_SECRET_KEY", SERVER); Deno.env.set("VAPI_API_KEY", TEST_KEY); Deno.env.set("VAPI_API_BASE", `${base}/vapi`);
    const res = await handle(new Request("http://fn", { method: "POST", headers: { authorization: `Bearer ${SERVER}` }, body: "{}" }));
    const out = await res.json();
    assertEquals([res.status, out.sent, out.ok], [200, 1, 1]);
    assertEquals(rpcs.map((r) => r.fn), ["zella_assistant_sync_claim", "zella_assistant_sync_dispatch", "zella_assistant_sync_result"]);
    assert(rpcs.every((r) => r.auth === `Bearer ${SERVER}`));
    assertEquals(vapi.requests.map((r) => [r.method, r.path, r.auth]), [["POST", "/assistant", `Bearer ${TEST_KEY}`]]);
    const [id] = [...vapi.assistants.keys()];
    assertEquals([rpcs[2].body.p_outcome, rpcs[2].body.p_vapi_id, rpcs[2].body.p_http_status], ["ok", id, 201]);
    assert(!JSON.stringify(rpcs).includes(TEST_KEY), "the Vapi key never reaches the database");
  } finally { ac.abort(); await srv.finished; Deno.env.delete("VAPI_API_BASE"); }
});
