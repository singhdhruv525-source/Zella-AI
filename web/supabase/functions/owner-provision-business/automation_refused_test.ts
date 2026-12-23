// cd web/supabase/functions/owner-provision-business && deno test --no-lock --allow-read --allow-env automation_refused_test.ts
// CodeAnt on #846 (setup_saves.ts:135): the plan rule names a refused automation by its stored name ("Lead reactivation"),
// but the wizard's row is its kind with another title ("Win back quiet customers"); the save names a standard one by
// its kind, so the step marks the right row. An industry rule keeps its own name, which is the row's.
import { assertEquals } from "jsr:@std/assert@1";
import { AUTOMATIONS, namedByKind } from "./index.ts";

Deno.test("a refused standard automation is named by its kind; a rule keeps its name", () => {
  const err = (automation?: string) => Object.assign(new Error("x"), automation === undefined ? {} : { automation });
  assertEquals((namedByKind(err(AUTOMATIONS.lead_reactivation.name)) as { automation?: string }).automation, "lead_reactivation");
  assertEquals((namedByKind(err(AUTOMATIONS.new_lead_callback.name)) as { automation?: string }).automation, "new_lead_callback");
  assertEquals((namedByKind(err("Membership renewal reminder")) as { automation?: string }).automation, "Membership renewal reminder");
  assertEquals("automation" in (namedByKind(err()) as object), false);
});
