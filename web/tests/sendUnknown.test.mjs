// A social reply whose provider gave no answer (sql/zella_send_unknown.sql, ARC-4, NN-11): Sending failed never calls it
// failed, says where to look, and offers both answers.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const page = readFileSync(new URL("../src/BusinessAccess.jsx", import.meta.url), "utf8");
test("a held reply says it may have been sent and offers It was sent beside Send again", () => {
  assert.match(page, /r\.unknown \? "May have been sent\. Check the conversation in your own inbox first"/);
  assert.match(page, /r\.unknown && <button[^>]*disabled=\{sending\.has\([^>]*onClick=\{\(\) => markSent\(r\)\}>It was sent</);
  assert.match(page, /className=\{r\.unknown \? "ba-unsure-row"/, "its whole note shows on a phone too");
  assert.match(page, /rpc\("zella_social_mark_sent", \{ p_business_id: workspace\.id, p_id: row\.id \}\)/);
});
