// The receptionist's starting name comes from one place (owner, 23 Dec 2026), a business's own name always comes first,
// and the names used before it never come back in product text.
import test from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { RECEPTIONIST, receptionistName } from "../src/receptionistName.js";

const root = fileURLToPath(new URL("../..", import.meta.url));
const read = (f) => readFileSync(root + f, "utf8");
const SOURCES = ["web/src/receptionistName.js", "web/supabase/functions/_shared/receptionistName.ts"];

test("the web app and the edge functions have the same name", () => {
  assert.equal(read(SOURCES[1]).match(/RECEPTIONIST = "([^"]+)"/)[1], RECEPTIONIST);
});

test("a business's own name comes first", () => {
  assert.equal(receptionistName({ receptionist: { name: "Sophie" } }), "Sophie");
  for (const w of [undefined, {}, { receptionist: null }, { receptionist: { name: "  " } }]) assert.equal(receptionistName(w), RECEPTIONIST);
});

test("page heads in the CRM name the business's own receptionist", () => {
  assert.match(read("web/src/BusinessControls.jsx"), /crumb=\{`\$\{receptionistName\(workspace\)\} and growth/);
  assert.match(read("web/src/siva/SivaHub.jsx"), /known = receptionistName\(workspace\)/);
});

// Product text: the web app, the edge functions and the help library. Not here: approved mock-ups (web/src/dev), tests,
// history, and a business's own saved name, which is data.
test("no earlier name, and no second copy of this one, in product text", () => {
  const files = execFileSync("git", ["ls-files", "web/src", "web/supabase/functions", "docs/help", "web/index.html"], { cwd: root, encoding: "utf8" }).trim().split("\n")
    .filter((f) => /\.(m?jsx?|ts|css|html|md)$/.test(f) && !f.startsWith("web/src/dev/") && !/[._]test\.\w+$/.test(f));
  assert.ok(files.length > 300, `${files.length} files read`);
  const bad = [];
  for (const f of files) {
    const text = read(f);
    for (const m of text.matchAll(new RegExp(`\\b(Ava|Lez|${RECEPTIONIST})\\b`, "g"))) {
      const generated = m[1] === RECEPTIONIST && (SOURCES.includes(f) || f.endsWith("support-assistant/library.ts"));
      if (!generated) bad.push(`${f}:${text.slice(0, m.index).split("\n").length} ${m[1]}`);
    }
  }
  assert.deepEqual(bad, [], "use RECEPTIONIST or receptionistName(workspace) from receptionistName");
});
