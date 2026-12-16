import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// CodeAnt design review on #823 (TextingProfileCard.jsx): a small owner button (.op-small, 32px) is at least the
// touch size (--zella-tap-min, 44px) on a touch screen (UX-19), as the kit's buttons are; a mouse keeps it compact.
const css = readFileSync(new URL("../src/OwnerPages.css", import.meta.url), "utf8");

test("a small owner button meets the touch size on a touch screen", () => {
  assert.match(css, /@media \(pointer: coarse\) \{\s*\.op-small\.op-small \{ min-height: var\(--zella-tap-min\); \}\s*\}/);
});

// CodeAnt design review on #823 (OwnerPages.css:75-77): the touch rule lost to rules that come later or weigh more
// (.us-fresh-actions .op-small at 36px, .owner-secondary-button at 39px). On a touch screen it now outweighs any one
// class rule, and the 36px rule applies only away from touch screens.
test("on a touch screen no later rule takes a small owner button below the touch size", () => {
  assert.match(css, /@media \(pointer: coarse\) \{\s*\.op-small\.op-small \{ min-height: var\(--zella-tap-min\); \}\s*\}/);
  const users = readFileSync(new URL("../src/UsersAccess.css", import.meta.url), "utf8");
  assert.doesNotMatch(users.replace(/@media not all and \(pointer: coarse\) \{[^}]*\}\s*\}/g, ""), /\.op-small \{[^}]*min-height: 36px/);
  assert.match(users, /@media not all and \(pointer: coarse\) \{\s*\.us-fresh-actions \.op-small \{ min-height: 36px; \}\s*\}/);
});
