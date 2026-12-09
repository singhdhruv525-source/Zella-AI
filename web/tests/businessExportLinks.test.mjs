// The business export's links dialog (D-264; coordinator's wording W3 on #692, 9 Dec): links last 24 hours at most, the
// export is kept for a while, and an erasure of a customer in it ends the export, so no new links, and the links already made may stop working sooner (the purge ends its files; coordinator's option A on the Impeccable Design Review nitpick, NN-11) (Impeccable Design
// Review on #692, BusinessExport.jsx:91)
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("the links dialog says an erasure ends the export and its links", () => {
  const src = readFileSync(new URL("../src/settings/panels/BusinessExport.jsx", import.meta.url), "utf8");
  assert.ok(src.includes("These links work until {when(links.linksExpireAt ?? links.expiresAt)} (24 hours at most). For new links later, download the export again while it is kept. If a customer in this export is erased, the export ends: you can't get new links for it, and these links may stop working sooner. Downloading is recorded in the audit log."));
});
