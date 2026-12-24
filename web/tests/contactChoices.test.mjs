import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { writesOff } from "../src/clients/clientModel.js";
import { contactChoices, contactKeys } from "../src/crm/contactChoices.js";

const free = { call: null, sms: null, email: null }, noCall = { ...free, call: "opted_out" };
function setup(answer) {
  const asked = [], due = []; let clock = 0;
  const store = contactChoices(async (ids, numbers) => { asked.push([ids, numbers]); return answer(ids, numbers); }, { now: () => clock, later: (f) => due.push(f) });
  return { store, asked, pass: (ms) => { clock += ms; }, run: async () => { for (const f of due.splice(0)) await f(); } };
}
const everyone = (over = {}) => (ids, numbers) => ({ people: Object.fromEntries(ids.map((i) => [i, over[i] ?? free])), numbers: Object.fromEntries(numbers.map((n) => [n, over[n] ?? { call: null, sms: null }])) });

test("nothing is a yes before the database said so; then each channel by itself", async () => {
  const { store, run } = setup(everyone({ b: noCall }));
  assert.equal(store.may(["pa"], "call"), "unknown");
  store.ask(["pa", "pb"]);
  assert.equal(store.may(["pa"], "call"), "unknown", "asked, not answered");
  await run();
  assert.deepEqual([store.may(["pa"], "call"), store.may(["pb"], "call"), store.may(["pb"], "sms")], ["yes", "no", "yes"]);
  assert.equal(store.may([], "call"), "unknown", "nobody to ask about");
});

test("a failed read, and someone the database left out, is never a yes; a failed one is asked again", async () => {
  let down = true;
  const { store, asked, run, pass } = setup((ids, n) => { if (down) throw new Error("down"); return everyone()(ids.filter((i) => i !== "gone"), n); });
  store.ask(["pa", "pgone"]); await run();
  assert.equal(store.may(["pa"], "call"), "unknown");
  store.ask(["pa"]); assert.equal(asked.length, 1, "not at once");
  down = false; pass(10001); store.ask(["pa", "pgone"]); await run();
  assert.deepEqual([store.may(["pa"], "call"), store.may(["pgone"], "call")], ["yes", "unknown"]);
});

test("the customer and another number both have to allow it", async () => {
  const { store, run } = setup(everyone({ "+1555": { call: "opted_out", sms: null } }));
  const keys = contactKeys({ id: "a", number: "+1555" });
  store.ask(["pa"]); await run();
  assert.equal(store.may(keys, "call"), "unknown", "the number isn't known yet");
  store.ask(keys); await run();
  assert.deepEqual([store.may(keys, "call"), store.may(keys, "sms")], ["no", "yes"]);
  assert.deepEqual([contactKeys({ id: null, number: "" }), contactKeys()], [[], []]);
});

test("one request for one moment, never more than the database takes, and an answer is kept a minute", async () => {
  const { store, asked, run, pass } = setup(everyone());
  const many = Array.from({ length: 250 }, (_, i) => `p${i}`), numbers = Array.from({ length: 60 }, (_, i) => `n${i}`);
  for (const k of [...many, ...numbers]) store.ask([k]);
  store.ask(["p1"]); await run();
  assert.deepEqual(asked.map(([p, n]) => [p.length, n.length]), [[200, 0], [50, 0], [0, 50], [0, 10]]);
  store.ask(["p1"]); await run(); assert.equal(asked.length, 4);
  pass(60001); store.ask(["p1"]);
  assert.equal(store.may(["p1"], "call"), "unknown", "an old yes isn't one while it is asked again");
  await run(); assert.equal(asked.length, 5);
});

test("something saved: every answer is asked again, and one on its way is dropped", async () => {
  let release, first = true;
  const due = [], store = contactChoices((ids, n) => (first ? new Promise((ok) => { release = () => ok(everyone()(ids, n)); }) : everyone({ a: noCall })(ids, n)), { later: (f) => due.push(f) });
  let told = 0; store.subscribe(() => { told += 1; });
  store.ask(["pa"]); const sent = due.shift()();
  store.forget(); first = false; assert.equal(told, 1);
  store.ask(["pa"]); release(); await sent;
  assert.equal(store.may(["pa"], "call"), "unknown", "the answer from before the change isn't used");
  await due.shift()(); assert.equal(store.may(["pa"], "call"), "no");
});

test("why there is no button: still asking, or it didn't load, which can be asked again at once", async () => {
  let down = true;
  const { store, asked, run } = setup((ids, n) => { if (down) throw new Error("down"); return everyone()(ids, n); });
  assert.equal(store.failed(["pa"]), false, "not asked yet");
  store.ask(["pa"]); assert.equal(store.failed(["pa"]), false, "asking");
  await run(); assert.equal(store.failed(["pa"]), true);
  store.ask(["pb"]); await run();
  down = false; store.again(); assert.equal(store.failed(["pa", "pb"]), false);
  await run(); assert.deepEqual([asked.length, asked.at(-1)[0], store.may(["pa", "pb"], "call"), store.failed(["pa"])], [3, ["a", "b"], "yes", false], "everyone it failed for, in one request");
});

test("greyed out, never gone: pressable for its reason, which a screen reader hears, and it never calls", () => {
  const link = readFileSync(new URL("../src/crm/ContactLink.jsx", import.meta.url), "utf8");
  assert.match(link, /aria-disabled="true" aria-label=\{label && `\$\{label\}\. \$\{reason\}`\}/);
  assert.match(link, /<PopoverContent side="top"/);
  assert.match(link, /return reason \? <OffButton \{\.\.\.props\} reason=\{reason\} again=\{again\}>/, "without the page's own onClick");
  assert.deepEqual([{ phone: "1", do_not_sms: true }, { phone: "1", email: "a", do_not_sms: true, do_not_email: true }, { phone: "1", do_not_contact: true }, { phone: "1" }, {}, null].map(writesOff), ["texts", "texts and emails", "all", null, null, null]);
});

// ---------- One rule, everywhere ----------
const files = (dir) => readdirSync(dir).flatMap((f) => { const p = `${dir}/${f}`; return statSync(p).isDirectory() ? files(p) : /\.jsx?$/.test(f) ? [p] : []; });
const root = new URL("../src", import.meta.url).pathname;
// not customers: the business's owner or support, Zella Voice's own address
const OTHERS = ["navigation/AdminPhone.jsx", "navigation/Sidebar.jsx", "signup/SignupFrame.jsx", "crm/ContactLink.jsx"];
test("every link that calls, texts or emails a customer asks first", () => {
  const found = files(root).filter((p) => !/\/(dev|admin|wizard)\//.test(p)).filter((p) => /[`"'](tel|sms|mailto):/.test(readFileSync(p, "utf8"))).map((p) => p.slice(root.length + 1));
  assert.deepEqual(found.filter((p) => !OTHERS.includes(p)), []);
  assert.match(readFileSync(`${root}/BusinessApp.jsx`, "utf8"), /<ContactChoices businessId=\{workspace\.id\} refreshKey=\{refreshKey\}>/);
});
