// The Authorization scheme is case-insensitive (RFC 9110): "bearer <key>" is accepted like "Bearer <key>"; the key
// itself is still compared exactly, in constant time. Nothing else gets past the check.
import { assertEquals } from "jsr:@std/assert@1";
import { handle } from "./index.ts";

Deno.env.set("SUPABASE_URL", "http://db.test");
Deno.env.set("ZELLA_SERVER_SECRET_KEY", "test-secret");
const realFetch = globalThis.fetch;
async function status(auth: string) {
  globalThis.fetch = (async () => new Response("null", { status: 200 })) as typeof fetch;
  try { return (await handle(new Request("http://fn/business-export", { method: "POST", headers: { authorization: auth } }))).status; }
  finally { globalThis.fetch = realFetch; }
}
Deno.test("bearer in any letter case passes the server-key check", async () => {
  for (const a of ["Bearer test-secret", "bearer test-secret", "BEARER test-secret"]) assertEquals((await status(a)) !== 403, true, a);
});
Deno.test("a wrong key, another scheme, or the key in another case is refused", async () => {
  for (const a of ["Bearer test-secreT", "Basic test-secret", "test-secret", "Bearer", "Bearer  test-secret x"]) assertEquals(await status(a), 403, a);
});
