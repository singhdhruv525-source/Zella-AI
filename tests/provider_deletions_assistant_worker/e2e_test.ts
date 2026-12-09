// provider-deletions (web/supabase/functions/provider-deletions/index.ts, unchanged) against the REAL deletion queue on
// the ISOLATED test database (ZDB; run.sh here; QA-1), with a fake Vapi in memory. Spec §3.5: a closed business's
// assistant is deleted and its row marked deleted; one whose metadata names another business is never deleted.
import { assertEquals } from "jsr:@std/assert@1";
import { type Deps, runOnce } from "../../web/supabase/functions/provider-deletions/index.ts";

const DB = Deno.env.get("ZDB")!, HOST = Deno.env.get("ZPG_HOST")!, PORT = Deno.env.get("ZPG_PORT")!;
if (!DB || !HOST.startsWith("/")) throw new Error("ZDB and a local socket ZPG_HOST are required (isolated test server only)");
const A = "7e000000-0000-4000-8000-00000000000a", B = "7e000000-0000-4000-8000-00000000000b";
async function q(sql: string): Promise<string> {
  const r = await new Deno.Command("psql", { args: ["-h", HOST, "-p", PORT, "-U", "postgres", "-d", DB, "-qtAX", "-v", "ON_ERROR_STOP=1", "-c", sql], stdout: "piped", stderr: "piped" }).output();
  if (!r.success) throw new Error("sql failed: " + new TextDecoder().decode(r.stderr));
  return new TextDecoder().decode(r.stdout).trim();
}
const lit = (v: unknown) => v === null || v === undefined ? "NULL" : typeof v === "number" ? String(v) : "'" + String(v).replaceAll("'", "''") + "'";
const rpc: Deps["rpc"] = async (fn, args) => {
  try {
    const out = await q(`begin; set local request.jwt.claims = '{"role":"service_role"}'; set local role service_role; select to_jsonb(public.${fn}(${Object.entries(args).map(([k, v]) => `${k} => ${lit(v)}`).join(", ")})); commit;`);
    return { ok: true, data: JSON.parse(out || "null") };
  } catch { return { ok: false, data: null }; }
};
const vapi = new Map<string, string | null>();   // assistant id -> metadata.zella_business_id
const deleted: string[] = [];
const deps: Deps = {
  rpc,
  vapiDelete: async (id, kind) => { deleted.push(`${kind}:${id}`); return vapi.delete(id) ? 200 : 404; },
  vapiAssistant: async (id) => (vapi.has(id) ? { status: 200, businessId: vapi.get(id)! } : { status: 404, businessId: null }),
};

Deno.test("a closed business's assistant is deleted at Vapi and its row marked deleted; a mismatched one is never deleted", async () => {
  // A has an active saved assistant; cancellation retires it and queues the deletion (sql/zella_assistant_sync_queue.sql)
  await q(`insert into public.business_assistants (business_id, lifecycle, sync, vapi_assistant_id, synced_generation, desired_generation)
           values ('${A}', 'active', 'in_sync', 'pd-asst-a', 1, 1), ('${B}', 'active', 'in_sync', 'pd-asst-b', 1, 1);
           update public.platform_settings set value = 'true' where key = 'vapi_deletion_live';
           update public.businesses set cancelled_at = now() where id in ('${A}', '${B}');`);
  assertEquals(await q(`select string_agg(external_id || '/' || reason || '/' || status, ',' order by external_id) from public.provider_deletions where object_kind = 'assistant'`),
    "pd-asst-a/business_deletion/queued,pd-asst-b/business_deletion/queued");
  vapi.set("pd-asst-a", A); vapi.set("pd-asst-b", A);   // B's id at Vapi says it is A's: never deleted for B
  const out = await runOnce(deps, true);
  assertEquals(out, { done: 1, not_found: 0, failed: 1, unrecorded: 0, held: 0, dispatch_failed: 0 });
  assertEquals(deleted, ["assistant:pd-asst-a"]);
  assertEquals([vapi.has("pd-asst-a"), vapi.has("pd-asst-b")], [false, true]);
  assertEquals(await q(`select string_agg(external_id || '/' || status || '/' || coalesce(last_error, '-'), ',' order by external_id) from public.provider_deletions where object_kind = 'assistant'`),
    "pd-asst-a/done/-,pd-asst-b/failed/not_ours");
  assertEquals(await q(`select string_agg(business_id || '/' || lifecycle, ',' order by business_id) from public.business_assistants`), `${A}/deleted,${B}/deletion_queued`);
  assertEquals(await q(`select count(*) || '/' || max(severity) from public.platform_alerts where kind = 'assistant_not_ours' and business_id = '${B}'`), "1/urgent");
  // an assistant already gone at Vapi is done as not_found, with no delete sent
  await q(`update public.provider_deletions set status = 'queued', next_attempt_at = now() - interval '1 second', last_error = null where external_id = 'pd-asst-b'`);
  vapi.delete("pd-asst-b"); deleted.length = 0;
  assertEquals((await runOnce(deps, true) as Record<string, number>).not_found, 1);
  assertEquals([deleted, await q(`select lifecycle from public.business_assistants where business_id = '${B}'`)], [[], "deleted"]);
});
