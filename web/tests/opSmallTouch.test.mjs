import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// CodeAnt design review on #823 (TextingProfileCard.jsx): a small owner button (.op-small, 32px) is at least the
// touch size (--zella-tap-min, 44px) on a touch screen (UX-19), as the kit's buttons are; a mouse keeps it compact.
const css = readFileSync(new URL("../src/OwnerPages.css", import.meta.url), "utf8");

test("a small owner button meets the touch size on a touch screen", () => {
  assert.match(css, /@media \(pointer: coarse\) \{\s*\.op-small \{ min-height: var\(--zella-tap-min\); \}\s*\}/);
});
