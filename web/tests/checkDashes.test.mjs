// The writing check (scripts/check-dashes.mjs) finds hyphens in text people read, including lowercase phrases held in
// variables, and leaves code alone (class lists, object keys, file names).
//   cd web && node --test tests/checkDashes.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, writeFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { spawnSync } from "node:child_process";

const SCRIPT = new URL("../scripts/check-dashes.mjs", import.meta.url).pathname;
function check(source) {
  const dir = mkdtempSync(join(tmpdir(), "check-dashes-"));
  try {
    writeFileSync(join(dir, "Sample.jsx"), source);
    const r = spawnSync(process.execPath, [SCRIPT, "--root", dir, "--list"], { encoding: "utf8" });
    return { code: r.status, out: r.stdout };
  } finally { rmSync(dir, { recursive: true, force: true }); }
}

test("a lowercase caption rendered through a variable is found", () => {
  const r = check('const caption = "please follow-up now";\nexport const C = () => <p>{caption}</p>;\n');
  assert.equal(r.code, 1);
  assert.match(r.out, /please follow-up now/);
});

test("code inside a sentence is taken out, the rest is still checked", () => {
  const r = check('export const title = "Follow-up requires X-Request-Id";\nexport const A = () => <p>{title}</p>;\n');
  assert.equal(r.code, 1);
  assert.match(r.out, /Follow-up requires/);
  assert.equal(check('export const t = "Send the X-Request-Id header";\n').code, 0);
  const css = check("export const A = () => <p>Follow-up reminders use a 1px solid border</p>;\n");
  assert.equal(css.code, 1);
  assert.match(css.out, /Follow-up reminders/);
  assert.equal(check("export const A = () => <p>A 1px solid-state sensor</p>;\n").code, 1);
});

test("JSX text, labels and long dashes are found", () => {
  assert.equal(check("export const A = () => <p>Book a check-in</p>;\n").code, 1);
  assert.equal(check('export const B = () => <input placeholder="e-mail" />;\n').code, 1);
  assert.equal(check('export const D = () => <p>{"Saved — thanks"}</p>;\n').code, 1);
});

test("a number before the hyphen is found: 8-digit, 5-minute, 12-hour", () => {
  const jsx = check("export const A = () => <p>Enter the 8-digit code.</p>;\n");
  assert.equal(jsx.code, 1);
  assert.match(jsx.out, /8-digit/);
  const str = check('export const hint = "Times start on a 5-minute mark";\n');
  assert.equal(str.code, 1);
  assert.match(str.out, /5-minute/);
  const label = check('export const A = () => <option label="12-hour" />;\n');
  assert.equal(label.code, 1);
  assert.match(label.out, /12-hour/);
  // a label prop given as an expression: title={`Auto-reload: ${name}`}
  const expr = check("export const A = ({ n }) => <Card title={`Auto-reload: ${n}`} />;\n");
  assert.equal(expr.code, 1);
  assert.match(expr.out, /Auto-reload/);
  // dates, phone numbers and ids are digits on both sides, and stay code
  assert.equal(check('export const d = "2026-11-27";\nexport const p = "Call (555) 010 0200 on 2026-11-27";\n').code, 0);
});

test("JSX text on a line of its own is found", () => {
  const r = check([
    "export const A = () => (",
    "  <p className=\"note\">",
    "    Showing them here needs a server-side token.",
    "  </p>",
    ");", "",
  ].join("\n"));
  assert.equal(r.code, 1);
  assert.match(r.out, /Sample\.jsx:3 {2}hyphen in text: Showing them here needs a server-side token\./);
  // text next to an expression is checked: "{n} follow-ups sent", "couldn't run{reason}"
  const expr = check("export const E = ({ n, r }) => <p><small>{n} follow-ups sent</small> The follow-up couldn't run{r}.</p>;\n");
  assert.equal(expr.code, 1);
  assert.equal((expr.out.match(/ {2}hyphen in text:/g) ?? []).length, 2, expr.out);
  // the text after an inline tag on the same line is checked too, once
  const mixed = check([
    "export const B = () => (",
    "  <p>",
    "    Use <strong>Save</strong> to keep a 8-digit code.",
    "  </p>",
    ");", "",
  ].join("\n"));
  assert.equal(mixed.code, 1);
  assert.equal((mixed.out.match(/ {2}hyphen in text:/g) ?? []).length, 1);
  // a second line of the same paragraph is still text
  const two = check("export const C = () => (\n  <p>\n    First line of words.\n    Then a follow-up line.\n  </p>\n);\n");
  assert.equal(two.code, 1);
  assert.match(two.out, /Sample\.jsx:4/);
});

test("a labelled sentence on a line of its own is text, and an object property is still code", () => {
  const label = check("export const L = () => (\n  <p>\n    Note: Enter a 8-digit code.\n  </p>\n);\n");
  assert.equal(label.code, 1);
  assert.match(label.out, /Sample\.jsx:3 {2}hyphen in text: Note: Enter a 8-digit code\./);
  const props = check([
    "export const o = {",
    "  className: \"pay-card\",",
    "  kind: \"one-off\",",
    "  size: compact,",
    "  view: x ? \"side-by-side\" : y,",
    "};", "",
  ].join("\n"));
  assert.equal(props.code, 0, props.out);
});

test("a > on its own line, after props spread over lines, opens the text", () => {
  const r = check([
    "export const A = ({ on }) => (",
    "  <p",
    "    className=\"note\"",
    "    aria-live=\"polite\"",
    "  >",
    "    Showing them needs a server-side token.",
    "  </p>",
    ");", "",
  ].join("\n"));
  assert.equal(r.code, 1);
  assert.match(r.out, /Sample\.jsx:6 {2}hyphen in text: Showing them needs a server-side token\./);
});

test("an opening tag with text after it on the same line keeps the text going onto the next lines", () => {
  const r = check([
    "export const A = () => (",
    "  <p className=\"note\">Calls go to the",
    "    on-call person after hours.",
    "  </p>",
    ");", "",
  ].join("\n"));
  assert.equal(r.code, 1);
  assert.match(r.out, /Sample\.jsx:3 {2}hyphen in text: on-call person after hours\./);
  // the words on the tag's own line are checked too
  const same = check(["export const B = () => (", "  <p>A follow-up note", "    and more.", "  </p>", ");", ""].join("\n"));
  assert.equal(same.code, 1);
  assert.match(same.out, /Sample\.jsx:2 {2}hyphen in text: A follow-up note/);
  // a tag left open at the end of the line (props follow) is not text
  assert.equal(check(["export const C = () => (", "  <Focus><div", "    className=\"x-y\"", "  >", "  </div></Focus>", ");", ""].join("\n")).code, 0);
});

test("a comparison ending in > opens no text; a > that closes props spread over lines still does", () => {
  const cmp = check([
    "export function big(first, pass, limit) {",
    "  const more = limit >",
    "    first-pass",
    "  return more;",
    "}", "",
  ].join("\n"));
  assert.equal(cmp.code, 0, cmp.out);
  const props = check(["export const A = () => (", "  <Card", "    title=\"x\"", "  >", "    Uses a server-side token.", "  </Card>", ");", ""].join("\n"));
  assert.equal(props.code, 1);
  assert.match(props.out, /Sample\.jsx:5/);
});

test("text after an expression is only read on JSX lines, not in plain code", () => {
  // object and call suffixes after a "}" in plain JS are code
  const code = check([
    "const opts = { a: 1 } as-is { b: 2 };",
    "function f() { return 1 } fall-back { x(); }", "",
  ].join("\n"));
  assert.equal(code.code, 0, code.out);
  // inside JSX it is wording
  const jsx = check("export const A = ({ n }) => <p>{n} follow-ups sent</p>;\n");
  assert.equal(jsx.code, 1);
  assert.match(jsx.out, /follow-ups sent/);
});

test("inline JSX expression suffixes include punctuation and fragment text", () => {
  const r = check([
    "export const A = ({ n }) => <>{n} follow-up calls</>;",
    "export const B = ({ n }) => <>{n}: follow-up calls</>;",
    "export const C = ({ n }) => <p>{n}: follow-up calls</p>;",
    "export const D = ({ n }) => <p>{n}; follow-up calls<br /></p>;",
    "export const E = ({ n }) => <p",
    '  className="count"',
    ">{n}: follow-up calls</p>;",
  ].join("\n"));
  assert.equal(r.code, 1);
  assert.deepEqual(r.out.split("\n").filter((l) => l.includes("hyphen in text:")), [
    "Sample.jsx:1  hyphen in text: follow-up calls",
    "Sample.jsx:2  hyphen in text: : follow-up calls",
    "Sample.jsx:3  hyphen in text: : follow-up calls",
    "Sample.jsx:4  hyphen in text: ; follow-up calls",
    "Sample.jsx:7  hyphen in text: : follow-up calls",
  ]);
});

test("object and ternary suffixes remain code even on lines with JSX", () => {
  const r = check([
    "const f = (ok, a, b, c) => ok ? {} : a-b < c;",
    "export const A = ({ ok, a, b, c }) => <p>{ok ? {} : a-b < c ? 1 : 2}</p>;",
    "export const B = ({ ok, a, b, c }) => <>{ok ? {} : a-b < c ? 1 : 2}</>;",
    "export const C = ({ ok, a, b, c }) => [<></>, ok ? {} : a-b < c];",
  ].join("\n"));
  assert.equal(r.code, 0, r.out);
});

test("a line that starts with an expression or a child element is checked after it", () => {
  const lines = (body) => check(["export const A = ({ name }) => (", "  <p>", ...body.map((l) => `    ${l}`), "  </p>", ");", ""].join("\n"));
  const expr = lines(["{name} has a follow-up due."]);
  assert.equal(expr.code, 1);
  assert.match(expr.out, /Sample\.jsx:3 {2}hyphen in text: has a follow-up due\./);
  const tag = lines(["<strong>Save</strong> keeps a 8-digit code."]);
  assert.equal(tag.code, 1);
  assert.match(tag.out, /Sample\.jsx:3 {2}hyphen in text: keeps a 8-digit code\./);
  const closing = lines(["Open <strong>", "Settings", "</strong> for the log-in options."]);
  assert.equal(closing.code, 1);
  assert.match(closing.out, /Sample\.jsx:5 {2}hyphen in text: for the log-in options\./);
});

test("an expression inside the text doesn't end it: the next line is still checked", () => {
  const r = check(["export const A = ({ name }) => (", "  <p>", "    Hello", "    {name}", "    and welcome to the check-in desk.", "  </p>", ");", ""].join("\n"));
  assert.equal(r.code, 1);
  assert.match(r.out, /Sample\.jsx:5 {2}hyphen in text: and welcome to the check-in desk\./);
  // a closing tag on its own still ends the text
  assert.equal(check(["export const B = (", "  <div>", "    <p>Hi</p>", "  </div>", ");", "const css = \"x-y\";", ""].join("\n")).code, 0);
});

test("a nested element's closing tag keeps the parent's text going; the parent's closing tag ends it", () => {
  const r = check([
    "export const A = () => (",
    "  <section>",
    "    <strong>",
    "      Title",
    "    </strong>",
    "    Text with a follow-up step.",
    "  </section>",
    ");",
    "const kind = { a: 1 };",
    "export const B = () => <div>{kind.a}</div>;", "",
  ].join("\n"));
  assert.equal(r.code, 1);
  assert.match(r.out, /Sample\.jsx:6 {2}hyphen in text: Text with a follow-up step\./);
  // after </section> the text has ended: a plain line of code that follows isn't read as text
  const after = check(["export const C = () => (", "  <section>", "    <strong>", "      Title", "    </strong>", "  </section>", ");",
    "hide-me", ""].join("\n"));
  assert.equal(after.code, 0, after.out);
});

test("control flow after a closing brace is code, but text after an expression is still checked", () => {
  const flow = check([
    "export function f(a, b) {",
    "  if (a) { go(); } else if (b-c) { stop(); }",
    "  try { go(); } catch (e-x) { stop(); }",
    "}", "",
  ].join("\n"));
  assert.equal(flow.code, 0, flow.out);
  const more = check([
    "export function g(a) {",
    "  if (a) { go(); } else { stop-it(); }",
    "  for (const x of a) { y(); } while (z-y) { w(); }",
    "  try { go(); } finally { stop(); }",
    "}", "",
  ].join("\n"));
  assert.equal(more.code, 0, more.out);
  // a word like "for" or "if" that starts visible text is still text
  const words = check("export const B = ({ n, m }) => <p>{n} for follow-up calls{m} if check-in is late</p>;\n");
  assert.equal(words.code, 1);
  assert.match(words.out, /for follow-up calls/);
  assert.match(words.out, /if check-in is late/);
  const text = check("export const A = ({ n }) => <p>{n} follow-ups sent</p>;\n");
  assert.equal(text.code, 1);
  assert.match(text.out, /follow-ups sent/);
});

test("code after a tag is not JSX text: expressions, props, arrow functions, statements", () => {
  const r = check([
    "export function A({ items, on }) {",
    "  const x = (",
    "    <ul>",
    "      {items.map((it) => <li key={it.id}>{it.name}</li>)}",
    "    </ul>",
    "  );",
    "  return (",
    "    <div>",
    "      <Button",
    "        aria-pressed={on}",
    "        data-test-id=\"save-row\"",
    "      >",
    "        Save",
    "      </Button>",
    "      {on && x}",
    "    </div>",
    "  );",
    "}",
    "const row = (v) => v > 0 ? \"x-y\" : \"y-z\";",
    "export const C = () => <i>{row(1)}</i>;", "",
  ].join("\n"));
  assert.equal(r.code, 0, r.out);
});

test("code is not text: class lists, object keys, file names", () => {
  const r = check([
    'export const A = ({ on }) => <button className={on ? "ba-btn ba-btn-primary" : "ba-btn"}>Save</button>;',
    'const ERR = { "row-level security": "Your role can\'t change this." };',
    'const note = "See the guide in n8n/GO-LIVE.md for details";',
    'const row = `<tr><td style="padding:6px 0;font-size:14px;text-align:right">${v}</td></tr>`;',
    "export default ERR;", "",
  ].join("\n"));
  assert.equal(r.code, 0, r.out);
});

test("a fragment holds text, and an entity is part of the text", () => {
  const frag = check("export const A = () => (\n  <>\n    Enter a 8-digit code.\n  </>\n);\n");
  assert.equal(frag.code, 1);
  assert.match(frag.out, /Sample\.jsx:3 {2}hyphen in text: Enter a 8-digit code\./);
  const entity = check("export const B = ({ n }) => <p>{n} 8-digit codes&nbsp;ready</p>;\n");
  assert.equal(entity.code, 1);
  assert.match(entity.out, /8-digit codes/);
  const multi = check("export const C = ({ n }) => (\n  <p>\n    {n} 8-digit codes&nbsp;ready\n  </p>\n);\n");
  assert.equal(multi.code, 1);
  assert.match(multi.out, /Sample\.jsx:3 /);
  const clean = check("export const D = () => (\n  <>\n    <p>Save&nbsp;changes</p>\n  </>\n);\n");
  assert.equal(clean.code, 0, clean.out);
});

test("an expression left open after a tag is code, and a tag with a callback still holds text", () => {
  const expr = check("export const B = ({ follow, up }) => (\n  <p>{\n    follow-up\n  }</p>\n);\n");
  assert.equal(expr.code, 0, expr.out);
  const nested = check("export const C = ({ a, b }) => (\n  <p>\n    Total:{\n      a-b\n    }\n  </p>\n);\n");
  assert.equal(nested.code, 0, nested.out);
  const callback = check("export const A = ({ save }) => (\n  <button onClick={() => save()}>\n    Send a follow-up.\n  </button>\n);\n");
  assert.equal(callback.code, 1);
  assert.match(callback.out, /Sample\.jsx:3 {2}hyphen in text: Send a follow-up\./);
  const after = check("export const D = ({ n }) => (\n  <p>{\n    n\n  }\n    A follow-up line.\n  </p>\n);\n");
  assert.equal(after.code, 1);
  assert.match(after.out, /A follow-up line/);
});

test("text resumes on the closing line of a multiline JSX expression", () => {
  const r = check([
    "export const A = ({ a, b }) => (",
    "  <p>{",
    "    (() => { return 0; })() +",
    "    a-b} A follow-up step.",
    "    Another check-in line.",
    "    {",
    "      a-b} For follow-up calls{",
    "      a-b} Save the 8-digit code.<br />",
    "  </p>",
    ");", "",
  ].join("\n"));
  assert.equal(r.code, 1);
  assert.deepEqual(r.out.split("\n").filter((l) => l.includes("hyphen in text:")).sort(), [
    "Sample.jsx:4  hyphen in text: A follow-up step.",
    "Sample.jsx:5  hyphen in text: Another check-in line.",
    "Sample.jsx:7  hyphen in text: For follow-up calls",
    "Sample.jsx:8  hyphen in text: Save the 8-digit code.",
  ]);
});

test("an element nested in an open expression holds text again", () => {
  const nested = check("export const A = ({ ready }) => (\n  <div>{\n    ready && (\n      <p>\n        Send a follow-up.\n      </p>\n    )\n  }</div>\n);\n");
  assert.equal(nested.code, 1);
  assert.match(nested.out, /Sample\.jsx:5 {2}hyphen in text: Send a follow-up\./);
  const maths = check("export const B = ({ a, b, ok }) => (\n  <div>{\n    ok && (\n      <p>{a}</p>\n    )\n  }{\n    a-b\n  }</div>\n);\n");
  assert.equal(maths.code, 0, maths.out);
});

test("a brace inside a quoted string doesn't open or close an expression", () => {
  const quoted = check("export const A = ({ f, a, b }) => (\n  <p>{\n    f(\"}\") && a-b\n  }</p>\n);\n");
  assert.equal(quoted.code, 0, quoted.out);
  const after = check("export const B = ({ f }) => (\n  <p>{f(\"{\")}\n    Send a follow-up.\n  </p>\n);\n");
  assert.equal(after.code, 1);
  assert.match(after.out, /Send a follow-up/);
});

test("a tag inside a string and a brace inside a regular expression are code", () => {
  const tagInString = check("export const A = ({ first, second }) => {\n  const element = <b>{\"<p>\"}</b>\n  return first-second;\n};\n");
  assert.equal(tagInString.code, 0, tagInString.out);
  const braceInRegex = check("export const B = ({ value, first, second }) => (\n  <p>{\n    /[}]/.test(value) &&\n    first-second\n  }</p>\n);\n");
  assert.equal(braceInRegex.code, 0, braceInRegex.out);
  const stillText = check("export const C = () => (\n  <p>\n    Don't send a follow-up.\n  </p>\n);\n");
  assert.equal(stillText.code, 1);
  assert.match(stillText.out, /Don't send a follow-up/);
});

test("words after a multiline expression closes are text again", () => {
  const after = check("export const A = ({ n }) => (\n  <p>{\n    n\n  } Send a follow-up.\n  </p>\n);\n");
  assert.equal(after.code, 1);
  assert.match(after.out, /Sample\.jsx:4 {2}hyphen in text: Send a follow-up\./);
  const code = check("export const B = ({ n, a, b }) => (\n  <p>{\n    n\n  })\n);\nexport const x = (a, b) => a-b;\n");
  assert.equal(code.code, 0, code.out);
});

// owner decision, 4 Dec 2026: standard billing words keep their hyphen, and only these (docs/DESIGN_SYSTEM.md, "Writing")
test("the billing words add-on(s), one-time, 6-digit, 5-day and sign-in pass, in any case; nothing else does", () => {
  for (const ok of [
    "export const A = () => <p>Add-ons are billed with the plan.</p>;\n",
    "export const B = () => <p>Choose your add-ons, then one add-on more.</p>;\n",
    'export const C = () => <Tab label="Add-ons" />;\n',
    'export const row = { label: "Setup fee (one-time)" };\n',
    "export const D = () => <p>Enter the 6-digit code.</p>;\n",
    'export const E = () => <Field label="6-digit code" />;\n',
    "export const F = () => (\n  <p>\n    First charge when the 5-day trial ends.\n  </p>\n);\n",
    'export const t = "Saving needs a second sign-in step.";\n',
    "export const G = () => <p>ONE-TIME setup fee. Sign-In again.</p>;\n",
  ]) {
    const r = check(ok);
    assert.equal(r.code, 0, `${ok}\n${r.out}`);
  }
  for (const [bad, word] of [
    ["export const A = () => <p>Book a follow-up call.</p>;\n", /follow-up/],
    ['export const B = () => <input placeholder="Your e-mail" />;\n', /e-mail/],
    ['export const C = () => <p>{"Saved \u2014 thanks"}</p>;\n', /long dash/],
    ["export const D = () => <p>Saved \u2013 thanks</p>;\n", /long dash/],
    // only the listed words: a near miss keeps its hyphen banned
    ["export const E = () => <p>Enter the 8-digit code.</p>;\n", /8-digit/],
    ["export const F = () => <p>A 7-day trial.</p>;\n", /7-day/],
    ["export const G = () => <p>Open the sign-in-page or the re-sign-in step.</p>;\n", /sign-in-page/],
    // CodeAnt on #227: an underscore is part of the word, not a boundary: "sign-in_page" keeps its hyphen banned
    ["export const H = () => <p>Open sign-in_page now.</p>;\n", /sign-in_page/],
    // CodeAnt on #227: "6-digit" only for a code and "5-day" only for the trial
    ["export const J = () => <p>Your 6-digit account number.</p>;\n", /6-digit/],
    ["export const K = () => <p>A 5-day week.</p>;\n", /5-day/],
    ["export const I = () => <p>See the page_sign-in note.</p>;\n", /page_sign-in/],
    ["export const H = () => <p>Two add-ons and a follow-up.</p>;\n", /follow-up/],
  ]) {
    const r = check(bad);
    assert.equal(r.code, 1, bad);
    assert.match(r.out, word);
  }
});

test("prefixed Tailwind class lists are code, and words next to them are still checked", () => {
  const cls = 'export const v = "tw:inline-flex tw:[a&]:hover:bg-primary/90 tw:focus-visible:ring-[3px] tw:has-[>svg]:px-3";\n';
  assert.equal(check(cls).code, 0);
  assert.equal(check('export const A = () => <div className="tw:flex tw:gap-2 tw:text-muted-foreground" />;\n').code, 0);
  const mixed = check('export const title = "Book a follow-up tw:flex";\nexport const A = () => <p>{title}</p>;\n');
  assert.equal(mixed.code, 1);
  assert.match(mixed.out, /follow-up/);
});

test("a CSS color-mix() formula is code", () => {
  assert.equal(check('const c = { a: "color-mix(in oklab, var(--primary) 65%, transparent)" };\nexport const A = () => <p style={{ color: c.a }}>Hi</p>;\n').code, 0);
  assert.equal(check('export const s = (i) => `color-mix(in oklab, var(--primary) ${25 + i}%, transparent)`;\n').code, 0);
});

// Owner decision D-317 (20 Dec 2026): an empty value shows one en dash on its own; a dash inside words is still found.
test("a lone en dash for an empty value is allowed", () => {
  assert.equal(check('export const EMPTY = "–";\n').code, 0);
  assert.equal(check("export const E = '–';\n").code, 0);
  assert.equal(check('export const A = ({ v }) => <td>{v ?? "–"}</td>;\n').code, 0);
  assert.equal(check("export const B = () => <td>–</td>;\n").code, 0);
  assert.equal(check("export const C = () => <td> – </td>;\n").code, 0);
});

test("an en dash inside a sentence, an em dash, or two dashes are still found", () => {
  for (const src of [
    'export const s = "Calls – all of them";\n',
    "export const A = () => <p>Calls – all of them</p>;\n",
    'export const s = "–";\nexport const t = "Paused – pay now";\n',
    'export const s = "—";\n',
    'export const s = "––";\n',
    "export const A = () => <td>– –</td>;\n",
  ]) {
    const r = check(src);
    assert.equal(r.code, 1, src);
    assert.match(r.out, /long dash/);
  }
});
