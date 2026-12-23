// Owner, 15 Dec 2026 (D-304): call recording can be switched on only while deletion at the voice provider is on. The
// per business dialog keeps On off and disabled until then, and says why; the database refuses either way.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { recordingOnBlock } from "../src/settings/panels/recordingWording.js";

test("why recording can't be switched on, or nothing when it can", () => {
  assert.equal(recordingOnBlock({ legal_approved: true, provider_deletion_on: true }), "");
  assert.equal(recordingOnBlock({ legal_approved: false, provider_deletion_on: true }), "Recording can't be switched on until legal approval is recorded.");
  assert.equal(recordingOnBlock({ legal_approved: true, provider_deletion_on: false }), "Recording can be turned on once deletion at the voice provider is switched on.");
  assert.equal(recordingOnBlock({ legal_approved: true }), "Recording can be turned on once deletion at the voice provider is switched on.");
  assert.equal(recordingOnBlock({ legal_approved: true, provider_deletion_on: null }),
    "Whether deletion at the voice provider is on couldn't be checked, so recording can't be turned on now. Reload to try again.");
});

test("the dialog keeps On disabled and says why", () => {
  const s = readFileSync(new URL("../src/settings/panels/RecordingPolicy.jsx", import.meta.url), "utf8");
  assert.match(s, /<option value="on" disabled=\{Boolean\(recordingOnBlock\(p\)\)\}>/);
  assert.match(s, /\{recordingOnBlock\(p\) && <Banner tone="warn">\{recordingOnBlock\(p\)\}<\/Banner>\}/);
  assert.match(s, /value=\{dialog\.on && !recordingOnBlock\(p\) \? "on" : "off"\}/);
});
