// Edge functions load the exact library versions this repository names (audit SB1). A range such as
// npm:@supabase/supabase-js@2 lets a deploy pick up a version nobody tested, so every npm: or jsr: import in a
// function's deno.json has a full x.y.z, and the deno.lock of every function whose code uses the import holds that same
// version with its integrity hash (billing-api maps supabase-js without using it, so its lock has nothing to hold).
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readdirSync, readFileSync } from "node:fs";

const FUNCTIONS = new URL("../supabase/functions/", import.meta.url);
const functions = readdirSync(FUNCTIONS, { withFileTypes: true })
  .filter((d) => d.isDirectory() && existsSync(new URL(`${d.name}/deno.json`, FUNCTIONS))).map((d) => d.name);
const EXACT = /^(npm|jsr):\/?((?:@[^/@]+\/)?[^/@]+)@(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)(\/.*)?$/;

const importsOf = (name) => {
  const config = JSON.parse(readFileSync(new URL(`${name}/deno.json`, FUNCTIONS), "utf8"));
  const maps = [config.imports ?? {}, ...Object.values(config.scopes ?? {})];
  return maps.flatMap((m) => Object.entries(m)).filter(([, v]) => /^(npm|jsr):/.test(v));
};
const uses = (name, key) => readdirSync(new URL(`${name}/`, FUNCTIONS)).filter((f) => f.endsWith(".ts"))
  .some((f) => readFileSync(new URL(`${name}/${f}`, FUNCTIONS), "utf8").includes(`from "${key}"`));

test("the check itself tells an exact version from a range", () => {
  for (const good of ["npm:@supabase/supabase-js@2.118.0", "npm:stripe@1.2.3/lib", "jsr:@std/assert@1.0.19", "npm:x@1.0.0-rc.1"]) assert.match(good, EXACT);
  for (const bad of ["npm:@supabase/supabase-js", "npm:@supabase/supabase-js@2", "npm:x@^1.2.3", "npm:x@~1.2.3", "npm:x@1.2", "npm:x@latest", "jsr:@std/assert@1", "npm:x@1.x.x"]) assert.doesNotMatch(bad, EXACT);
});

test("every npm: and jsr: import in every function's deno.json has an exact version", () => {
  assert.ok(functions.length > 20, "the functions were found");
  const loose = functions.flatMap((f) => importsOf(f).filter(([, v]) => !EXACT.test(v)).map(([, v]) => `${f}: ${v}`));
  assert.deepEqual(loose, []);
});

test("every function that uses such an import commits a deno.lock that holds that version, and only that one", () => {
  const wrong = [];
  let checked = 0;
  for (const f of functions) for (const [key, spec] of importsOf(f)) {
    if (!uses(f, key)) continue;
    checked++;
    const lockFile = new URL(`${f}/deno.lock`, FUNCTIONS);
    if (!existsSync(lockFile)) { wrong.push(`${f}: no deno.lock`); continue; }
    const [, registry, name, version] = spec.match(EXACT) ?? [];
    if (!version) { wrong.push(`${f}: ${spec} is not exact`); continue; }
    const held = Object.entries(JSON.parse(readFileSync(lockFile, "utf8"))[registry] ?? {}).filter(([k]) => k.startsWith(`${name}@`));
    if (held.length !== 1 || !(held[0][0] === `${name}@${version}` || held[0][0].startsWith(`${name}@${version}_`)) || !held[0][1].integrity) {
      wrong.push(`${f}: deno.lock holds ${held.map(([k]) => k).join(", ") || `no ${name}`}, deno.json asks for ${version}`);
    }
  }
  assert.ok(checked >= 7, "the functions that import supabase-js were found");
  assert.deepEqual(wrong, []);
});

// Deno compares the lock with deno.json by the text of the import, so a lock that holds the right version under an older
// text ("...@2") is out of date: --frozen refuses it and a plain run rewrites it.
test("every deno.lock names exactly what its function's deno.json asks for", () => {
  const wrong = [];
  let checked = 0;
  const nameOf = (spec) => spec.replace(/^(npm|jsr):\/?/, "").match(/^(@[^/@]+\/)?[^/@]+/)[0];
  for (const f of functions) {
    const asked = importsOf(f).map(([, v]) => v).sort();
    const lockFile = new URL(`${f}/deno.lock`, FUNCTIONS);
    if (!existsSync(lockFile)) { if (asked.length) wrong.push(`${f}: no deno.lock`); continue; }
    checked++;
    const lock = JSON.parse(readFileSync(lockFile, "utf8"));
    const listed = [...(lock.workspace?.dependencies ?? [])].sort();
    if (listed.join() !== asked.join()) wrong.push(`${f}: workspace.dependencies [${listed}], deno.json [${asked}]`);
    for (const [key, spec] of importsOf(f)) {
      const same = Object.entries(lock.specifiers ?? {}).filter(([k]) => k.startsWith(spec.slice(0, 4)) && nameOf(k) === nameOf(spec));
      // an import no code uses is never resolved, so the lock has no specifier for it (billing-api)
      if (!same.length && !uses(f, key)) continue;
      if (same.length !== 1 || same[0][0] !== spec || !(same[0][1] === spec.match(EXACT)?.[3] || same[0][1].startsWith(`${spec.match(EXACT)?.[3]}_`))) {
        wrong.push(`${f}: specifiers ${JSON.stringify(Object.fromEntries(same))}, deno.json ${spec}`);
      }
    }
  }
  assert.ok(checked >= 19, "the locks were found");
  assert.deepEqual(wrong, []);
});
