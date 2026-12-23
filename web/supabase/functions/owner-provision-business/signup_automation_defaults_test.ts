// Self sign-up's setting up saves the same automations the setup wizard saves for a new business of the same industry
// (owner, 22 Dec 2026: on from the start, D-351). sql/zella_signup_provision.sql holds them as data
// (zella_signup_automation_inputs); this test rebuilds that data's rows for every industry and checks they are exactly
// what the wizard sends: the industry's defaults (web/src/industryAutomations.js automationDefaultsFor) made into the
// setup save's rows (automationStandard). A change to either side without the other fails here.
import { assertEquals } from "jsr:@std/assert@1";
import { automationStandard } from "./index.ts";
import { AUTOMATION_INDUSTRY_KEYS, automationDefaultsFor } from "../../../src/industryAutomations.js";

// the web's lists are typed readonly; the wizard sends them as plain JSON, so they are read as JSON here
const wizardRows = (key: string) => JSON.parse(JSON.stringify(automationStandard(automationDefaultsFor(key)))) as ReturnType<typeof rows>;

type Def = { order: string[]; definitions: Record<string, { name: string; description: string; actions: unknown[] }>;
  sets: Record<string, { enabled: boolean; config: unknown }>[]; industries: Record<string, number> };

async function sqlDefaults(): Promise<Def> {
  const sql = await Deno.readTextFile(new URL("../../../../sql/zella_signup_provision.sql", import.meta.url));
  const m = /v_def constant jsonb := \$json\$([\s\S]*?)\$json\$::jsonb/.exec(sql);
  if (!m) throw new Error("the defaults are not in sql/zella_signup_provision.sql");
  return JSON.parse(m[1]);
}

const rows = (d: Def, key: string) => {
  const set = d.sets[d.industries[key] ?? d.industries.base];
  return d.order.map((t) => ({ trigger_type: t, enabled: set[t].enabled, name: d.definitions[t].name,
    description: d.definitions[t].description, trigger_config: set[t].config, actions: d.definitions[t].actions }));
};

Deno.test("sign-up's automations are the wizard's for every industry", async () => {
  const d = await sqlDefaults();
  assertEquals(Object.keys(d.industries).sort(), ["base", ...AUTOMATION_INDUSTRY_KEYS].sort());
  for (const key of AUTOMATION_INDUSTRY_KEYS) assertEquals(rows(d, key), wizardRows(key), key);
  // an industry with no defaults of its own (and "Other") gets the base ones, as the wizard does
  assertEquals(rows(d, "base"), wizardRows(""));
  assertEquals(rows(d, "nosuchindustry"), wizardRows("No such industry"));
});

Deno.test("an industry's name finds its defaults the way the wizard does", () => {
  // the SQL reads lower(regexp_replace(name, '[^A-Za-z]', '', 'g')); the wizard lowercases and keeps letters only
  const sqlKey = (name: string) => name.replace(/[^A-Za-z]/g, "").toLowerCase();
  for (const name of ["Beauty & Salon", "Real Estate", "Pet Care / Veterinary", "HVAC"]) {
    assertEquals(automationDefaultsFor(name), automationDefaultsFor(sqlKey(name)), name);
  }
});
