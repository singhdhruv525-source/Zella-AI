// D-92 (owner, 4 Dec 2026): the export email's link opens /export#j=<export>&t=<code>, a small Zella Voice page with
// one "Download your export" button and no sign in. Opening the page asks the server for nothing (a mail scanner that
// opens the link gets nothing, SEC-20); only the button's press does. The code leaves the address bar once read.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const page = readFileSync(new URL("../src/ExportLinkPage.jsx", import.meta.url), "utf8");
const app = readFileSync(new URL("../src/App.jsx", import.meta.url), "utf8");

test("/export is its own public page, loaded on its own (no admin code)", async () => {
  const { publicRoute } = await import("../src/publicRoute.js");
  assert.equal(publicRoute("/export"), "export");
  assert.equal(publicRoute("/export/"), "export");
  assert.match(app, /const ExportLinkPage = lazy\(\(\) => import\("\.\/ExportLinkPage"\)\)/);
  assert.match(app, /route === "export"/);
});

test("the page asks the server only when the button is pressed, never on load", () => {
  const invokes = [...page.matchAll(/functions\.invoke\("export-link"/g)];
  assert.equal(invokes.length, 1);
  const start = page.indexOf("useEffect(");
  const effect = page.slice(start, page.indexOf("}, [link]);", start));   // the effect's whole body, nothing after it
  assert.ok(effect.length > 0 && effect.length < 400, "the effect was not found");
  assert.doesNotMatch(effect, /invoke/, "the page calls the server on load");
  assert.match(page, /async function download\(\)/);
  assert.match(page, /onClick=\{download\}/);
  assert.match(page, />\{busy \? "Getting your files…" : "Download your export"\}</);
});

// CodeAnt P1 (#269): the code is read from the fragment, never the query string, so the first request for /export (and
// any referrer) carries no code: hosting and proxy logs never hold a working link
test("the link is read from the fragment, never from the query string", () => {
  assert.match(page, /readExportLink\(window\.location\.hash\)/);
  assert.doesNotMatch(page, /readExportLink\(window\.location\.search\)/);
});

test("the code leaves the address bar as soon as it is read, and the words say what happened", () => {
  assert.match(page, /window\.history\.replaceState\(null, "", window\.location\.pathname\)/);
  for (const words of ["This link has expired", "This link doesn't open an export", "Too many tries"]) assert.ok(page.includes(words), words);
});

// Design nitpick on #269: the export id is read in the endpoint's canonical UUID shape, so a malformed id shows the
// invalid-link words without a button
test("a malformed export id is an invalid link", () => {
  assert.match(page, /\/\^\[0-9a-f\]\{8\}-\[0-9a-f\]\{4\}-\[0-9a-f\]\{4\}-\[0-9a-f\]\{4\}-\[0-9a-f\]\{12\}\$\/\.test\(job\)/);
});
