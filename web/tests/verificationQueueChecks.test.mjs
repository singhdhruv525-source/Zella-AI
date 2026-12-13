// The older Verification page (the fallback when the desk's server functions aren't installed) must send the checklist
// and the status the admin saw: document_review now refuses a verify without all three checks (I8, setup backend).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const q = readFileSync(new URL("../src/VerificationQueue.jsx", import.meta.url), "utf8");

test("verify asks for the three checks and sends them with the status the admin saw", () => {
  assert.match(q, /import \{ CHECKS, checksComplete, decideError, [^}]*\blistOutdated\b[^}]*\} from "\.\/admin\/verification\.js";/);
  assert.match(q, /callOwnerFunction\("document_review", \{ documentId: doc\.id, status: next, note, expectedStatus: doc\.status, checks \}\)/);
  assert.match(q, /disabled=\{Boolean\(busy\) \|\| !checksComplete\(checks\)\}/);
});

test("reject needs a reason of at least 10 characters; refusals are shown in words", () => {
  assert.match(q, /disabled=\{reason\.trim\(\)\.length < 10 \|\| Boolean\(busy\)\}/);
  assert.match(q, /setDialogError\(err\?\.code \? decideError\(err\) : friendlyError\(err\)\)/);
});
