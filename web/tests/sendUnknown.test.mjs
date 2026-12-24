// A social reply whose provider gave no answer (sql/zella_send_unknown.sql, ARC-4, NN-11): Sending failed never calls it
// failed, says where to look, and offers both answers.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { inFlight } from "../src/crm/inFlight.js";
import { failedReason } from "../src/copy/sendReasons.js";
const page = readFileSync(new URL("../src/messages/SendingFailed.jsx", import.meta.url), "utf8");
test("a held reply says it may have been sent and offers It was sent beside Send again", () => {
  assert.match(page, />\{why\(r\)\}\. /);
  assert.equal(failedReason({ kind: "social", unknown: true, error: "no_clear_answer_503" }), "May have been sent. Check the conversation in your own inbox first");
  assert.match(page, /r\.unknown \? "Delivery unknown" : "Not sent"/, "never called failed");
  assert.match(page, /r\.unknown && <Button disabled=\{busy\(r\)\} onClick=\{\(\) => markSent\(r\)\}>\{working\.has\(`sent-\$\{r\.key\}`\) \? "Saving…" : "It was sent"\}</);
  assert.match(page, /<li key=\{r\.key\} className="tw:flex tw:flex-wrap /, "every row shows its whole reason on a phone, with full size buttons");
  assert.match(page, /rpc\("zella_social_mark_sent", \{ p_business_id: workspace\.id, p_id: r\.id \}\)/);
});

test("sending one again that may have been sent asks first, in words; a plain failure doesn't", () => {
  assert.match(page, /onClick=\{\(\) => \(r\.unknown \? setAsking\(r\) : again\(r\)\)\}/);
  assert.match(page, /<AlertDialogAction onClick=\{\(\) => again\(asking\)\}>/);
});

// CodeAnt on PR 951: both buttons shared one key, so "It was sent" made the other one say "Sending again…"
test("each button has its own key: only the one that was pressed says it is working, and both are off meanwhile", () => {
  assert.match(page, /key: `\$\{r\.type\}-\$\{r\.id\}`/);
  assert.match(page, /const busy = \(r\) => working\.has\(`again-\$\{r\.key\}`\) \|\| working\.has\(`sent-\$\{r\.key\}`\);/);
  assert.match(page, /run\(`\$\{what\}-\$\{r\.key\}`, [^\n]*\[`\$\{other\}-\$\{r\.key\}`\]\)/);
  assert.match(page, /act\(r, "again", "sent", [^\n]*zella_retry_failed/);
  assert.match(page, /act\(r, "sent", "again", [^\n]*zella_social_mark_sent/);
  assert.match(page, /working\.has\(`again-\$\{r\.key\}`\) \? "Sending again…" : "Send again"/);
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

test("a typed message in the list goes to its own function, and says what is known about it", () => {
  assert.match(page, /\["messages", "message", "Message"\]/);
  assert.match(page, /r\.kind === "message" \? decide\(r, false\)/); assert.match(page, /r\.kind === "message" \? decide\(r, true\)/);
  assert.match(page, /rpc\("zella_typed_decide", \{ p_business_id: workspace\.id, p_id: r\.id, p_sent: sent \}\)/);
  assert.equal(failedReason({ type: "message", unknown: true, error: "x" }), "Delivery couldn't be confirmed. It may have been sent");
});
