// Zella Voice - assistant-sync: server-only worker that keeps each business's saved Vapi assistant in step with its
// settings (owner decision D-276; the logic and its contract are in logic.ts). Woken by the database scheduler, never by
// a browser: POST {} runs the queue, POST {"task":"orphans"} the daily orphan sweep. verify_jwt is off: the server key
// is not a JWT; it is compared here in constant time. No CORS. Needs VAPI_API_KEY (never logged); nothing is sent while
// dedicated_receptionist_live is off (the database answers dry_run).
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { handle } from "./logic.ts";
export { handle };
if (import.meta.main) Deno.serve((req) => handle(req));
