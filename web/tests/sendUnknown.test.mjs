// A social reply whose provider gave no answer (sql/zella_send_unknown.sql, ARC-4, NN-11): Sending failed never calls it
// failed, says where to look, and offers both answers.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { inFlight } from "../src/crm/inFlight.js";
import { failedReason } from "../src/copy/sendReasons.js";
const page = readFileSync(new URL("../src/BusinessAccess.jsx", import.meta.url), "utf8");
test("a held reply says it may have been sent and offers It was sent beside Send again", () => {
  assert.match(page, /<small>\{failedReason\(r\)\}\. /);
  assert.equal(failedReason({ kind: "social", unknown: true, error: "no_clear_answer_503" }), "May have been sent. Check the conversation in your own inbox first");
  assert.match(page, /r\.unknown && <button[^>]*disabled=\{busy\(r\)\} onClick=\{\(\) => markSent\(r\)\}>\{sending\.has\(sentKey\(r\)\) \? "Saving…" : "It was sent"\}</);
  assert.match(page, /<li key=[^>]* className="ba-failed-row">/, "every row shows its whole reason on a phone, with full size buttons");
  assert.match(page, /rpc\("zella_social_mark_sent", \{ p_business_id: workspace\.id, p_id: row\.id \}\)/);
});

// CodeAnt on PR 951: both buttons shared one key, so "It was sent" made the other one say "Sending again…"
test("each button has its own key: only the one that was pressed says it is working, and both are off meanwhile", () => {
  assert.match(page, /const againKey = \(r\) => `again-\$\{r\.kind\}-\$\{r\.id\}`;/);
  assert.match(page, /const sentKey = \(r\) => `sent-\$\{r\.kind\}-\$\{r\.id\}`;/);
  assert.match(page, /const busy = \(r\) => sending\.has\(againKey\(r\)\) \|\| sending\.has\(sentKey\(r\)\);/);
  assert.match(page, /run\(againKey\(row\), [^\n]*zella_retry_failed[^\n]*\[sentKey\(row\)\]\)/);
  assert.match(page, /run\(sentKey\(row\), [^\n]*zella_social_mark_sent[^\n]*\[againKey\(row\)\]\)/);
  assert.match(page, /disabled=\{busy\(r\)\} onClick=\{\(\) => retry\(r\)\}>\{sending\.has\(againKey\(r\)\) \? "Sending again…" : "Send again"\}</);
});

test("a request waits while the item's other action is still running, even before the screen redraws", async () => {
  const flight = inFlight();
  let done, asked = 0;
  const first = flight.run("sent-social-1", () => new Promise((r) => { done = r; }), ["again-social-1"]);
  const work = async () => { asked += 1; return "ok"; };
  assert.deepEqual(await flight.run("again-social-1", work, ["sent-social-1"]), { skipped: true });
  assert.deepEqual([...flight.ids()], ["sent-social-1"], "only the pressed button is working");
  assert.equal(asked, 0);
  done("ok"); await first;
  assert.deepEqual(await flight.run("again-social-1", work, ["sent-social-1"]), { value: "ok" });
});
