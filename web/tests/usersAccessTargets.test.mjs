// Design review (UX-19): the row actions on Users and access (Ask to step down, Ask to remove or change, Ask to make
// owner, Remove access, Restore access) measured 18 to 26 px tall; every one is a 44 px target.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("every row action on Users and access is at least 44 px tall", () => {
  const css = readFileSync(new URL("../src/UsersAccess.css", import.meta.url), "utf8");
  assert.match(css, /\.us-actions > button \{[^}]*min-height: 44px;/);
});
