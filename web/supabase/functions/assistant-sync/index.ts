// Zella Voice - assistant-sync: server-only worker that keeps each business's saved Vapi assistant in step with its
// settings (owner decision D-276; the logic and its contract are in logic.ts). Woken by database events, never by a
// browser: marking work calls it with { task: 'sync', not_before } (sql/zella_assistant_sync_wake.sql), a 15 minute
// timer is only the safety net, and {"task":"orphans"} runs the daily orphan sweep. verify_jwt is off: the caller sends
// the server key (compared here in constant time) or the Vault wake secret (checked by the database). No CORS. Needs VAPI_API_KEY (never logged); nothing is sent while
// dedicated_receptionist_live is off (the database answers dry_run).
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { handle } from "./logic.ts";
export { handle };
if (import.meta.main) Deno.serve((req) => handle(req));
