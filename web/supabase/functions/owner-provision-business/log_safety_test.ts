// PRV-7, BE-7: these failure logs name the error by its stable fields only (_shared/error_tag.ts), never the whole
// PostgREST or Auth error object, whose message and details can quote row values, and never the n8n event payload
// (only its fixed event name).
import { assert } from "jsr:@std/assert@1";

const src = Deno.readTextFileSync(new URL("./index.ts", import.meta.url));
const LINES = ["Audit log write failed", "Audit failure alert failed", "n8n event failed", "Owner membership insert failed",
  "Platform admin verification failed", "Dashboard data query failed", "Setup action ${action} failed", "Platform dashboard function failed"];

Deno.test("failure logs pass only errorTag(...) and a fixed context string", () => {
  for (const text of LINES) {
    const at = src.indexOf(text);
    assert(at > 0, `log line not found: ${text}`);
    const line = src.slice(src.lastIndexOf("\n", at) + 1, src.indexOf("\n", at));
    assert(/console\.error\([`"][^`"]+[`"], (event, )?errorTag\(\w+\)\)/.test(line), `unsafe log: ${line.trim()}`);
  }
});
