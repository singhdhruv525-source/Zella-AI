import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// Document link page (/documents): a busy or unavailable answer offers a retry that reuses the link read on first load,
// so the code never goes back into the address bar (SEC-16) and the reader is not sent back to the email.
const page = readFileSync(new URL("../src/DocumentPage.jsx", import.meta.url), "utf8");

test("busy and unavailable offer Try again; invalid and expired do not", () => {
  assert.match(page, /const RETRYABLE = new Set\(\["busy", "unavailable"\]\)/);
  assert.match(page, /RETRYABLE\.has\(state\.problem\)\s*&&[\s\S]*?>Try again<\/button>/);
});

test("retry reuses the retained link and never puts the code back in the address bar", () => {
  assert.match(page, /useMemo\(\(\) => readDocumentLink\(window\.location\.search\), \[\]\)/);
  assert.match(page, /invoke\("document-link", \{ body: link \}\)/);
  assert.match(page, /\[link, attempt\]/);
  assert.doesNotMatch(page, /pushState|location\.(href|assign|reload)|location\.search\s*=/);
  // the address bar is cleared once, on the first read only
  assert.equal((page.match(/replaceState/g) ?? []).length, 1);
});
