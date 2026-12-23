import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../src/admin/ApprovalPopup.jsx", import.meta.url), "utf8");

// CodeAnt on #822: Later belongs to the admin who chose it, not to the browser tab
test("Later is saved under the signed-in admin's id, and nothing pops up before that id is known", () => {
  assert.match(src, /const laterKey = \(uid\) => `\$\{LATER_KEY\}:\$\{uid\}`;/);
  assert.match(src, /sessionStorage\.getItem\(laterKey\(uid\)\)/);
  assert.match(src, /sessionStorage\.setItem\(laterKey\(uid\), JSON\.stringify\(ids\)\)/);
  assert.doesNotMatch(src, /sessionStorage\.(get|set)Item\(LATER_KEY\b/);
  assert.match(src, /supabase\.auth\.onAuthStateChange/);
  assert.match(src, /if \(uid === undefined\) return toastNode;/);
});
