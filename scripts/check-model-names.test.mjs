// Tests for scripts/check-model-names.mjs (REL-11: no AI model names in commits, code, docs or pull requests).
// Run: node --test scripts/check-model-names.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  MODEL_NAME_PATTERNS,
  ALLOWED_PATHS,
  COMMIT_CUTOFF,
  findModelNames,
  parseAddedLines,
  checkAddedLines,
  checkCommits,
  checkPrText,
  readCommits,
} from "./check-model-names.mjs";

// Model names are built from pieces so this test file itself passes the check it tests.
const C = "Clau" + "de";
const OPUS = C + " Op" + "us";
const SONNET_ID = "clau" + "de-son" + "net-5";
const HAIKU_ID = "clau" + "de-hai" + "ku-5-5";
const FABLE = C + " Fa" + "ble";
const OLD_ID = "clau" + "de-3-5-son" + "net-20241022";
const G4O = "gp" + "t-4o";
const G5 = "GP" + "T-5";
const G4 = "GP" + "T-4";
const GM = "Gem" + "ini";
const LL = "Lla" + "ma";

const words = (text) => findModelNames(text).map((h) => h.word);

function diff(file, startLine, added, { removed = [] } = {}) {
  const lines = [
    `diff --git a/${file} b/${file}`,
    "index 1111111..2222222 100644",
    `--- a/${file}`,
    `+++ b/${file}`,
    `@@ -${startLine},${removed.length} +${startLine},${added.length} @@`,
    ...removed.map((l) => "-" + l),
    ...added.map((l) => "+" + l),
  ];
  return lines.join("\n") + "\n";
}

test("the pattern list is one constant with every family", () => {
  assert.ok(Array.isArray(MODEL_NAME_PATTERNS) && MODEL_NAME_PATTERNS.length > 0);
  for (const name of [OPUS, C + " Son" + "net", C + " Hai" + "ku", FABLE, SONNET_ID, HAIKU_ID,
    "clau" + "de-op" + "us-4-6", "clau" + "de-fa" + "ble-1", OLD_ID, G4, G5, G4O, GM, LL]) {
    assert.equal(findModelNames(`uses ${name} here`).length, 1, name);
  }
});

test("matching ignores case", () => {
  assert.deepEqual(words("we tried " + "cLaUdE" + " oPuS" + " today"), ["cLaUdE" + " oPuS"]);
  assert.deepEqual(words("Gp" + "T-4O and " + "GEMI" + "NI"), ["Gp" + "T-4O", "GEMI" + "NI"]);
  assert.deepEqual(words(SONNET_ID.toUpperCase()), [SONNET_ID.toUpperCase()]);
});

test("allowed text is never flagged", () => {
  assert.deepEqual(words(C), []);
  assert.deepEqual(words(`${C} wrote this. Ask ${C}.`), []);
  assert.deepEqual(words(`${C} Code`), []);
  assert.deepEqual(words(`Generated with [${C} Code](https://claude.com/claude-code)`), []);
  assert.deepEqual(words("https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN"), []);
  assert.deepEqual(words("see https://claude.ai/some/" + "clau" + "de-op" + "us-page"), []);
  assert.deepEqual(words("see https://www.claude.com/" + GM + " ok"), []);
  assert.deepEqual(words(`Co-Authored-By: ${C} <noreply@anthropic.com>`), []);
  assert.deepEqual(words("Claude-Session: https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN"), []);
  assert.deepEqual(words("Ollama and llamas and Geminid"), []);
});

test("a URL that is not claude.ai or claude.com is still checked", () => {
  assert.deepEqual(words("https://example.com/" + SONNET_ID), [SONNET_ID]);
});

test("parseAddedLines gives the file and new line number of each added line only", () => {
  const d = diff("web/src/a.js", 10, ["one", "two"], { removed: ["old " + OPUS] }) +
    diff("docs/b.md", 3, ["+++ not a header"]);
  assert.deepEqual(parseAddedLines(d), [
    { file: "web/src/a.js", line: 10, text: "one" },
    { file: "web/src/a.js", line: 11, text: "two" },
    { file: "docs/b.md", line: 3, text: "+++ not a header" },
  ]);
});

test("parseAddedLines skips deleted files and the no-newline marker", () => {
  const d = [
    "diff --git a/gone.txt b/gone.txt", "deleted file mode 100644", "--- a/gone.txt", "+++ /dev/null",
    "@@ -1 +0,0 @@", "-" + OPUS,
    "diff --git a/new.txt b/new.txt", "new file mode 100644", "--- /dev/null", "+++ b/new.txt",
    "@@ -0,0 +1 @@", "+fine", "\\ No newline at end of file", "",
  ].join("\n");
  assert.deepEqual(parseAddedLines(d), [{ file: "new.txt", line: 1, text: "fine" }]);
});

test("a hit in an added line fails with the file, line, word and a fix", () => {
  const r = checkAddedLines(diff("web/src/page.jsx", 42, ["const ok = 1;", `// tuned for ${OPUS}`]));
  assert.equal(r.errors.length, 1);
  const msg = r.errors[0];
  assert.match(msg, /web\/src\/page\.jsx:43/);
  assert.ok(msg.includes(`"${OPUS}"`), msg);
  assert.match(msg, /REL-11/);
  assert.match(msg, /remove|replace/i);
});

test("removed lines and untouched lines are not checked", () => {
  const r = checkAddedLines(diff("docs/x.md", 5, ["plain words"], { removed: [`used ${OPUS}`] }));
  assert.deepEqual(r.errors, []);
});

test("mixed case in an added line fails", () => {
  const r = checkAddedLines(diff("docs/y.md", 1, ["We use " + "gEm" + "InI" + " now"]));
  assert.equal(r.errors.length, 1);
  assert.ok(r.errors[0].includes('"gEm' + 'InI"'));
});

// A sample allow-list, used only by these tests. The real list (ALLOWED_PATHS) is empty until the owner approves entries.
const SAMPLE_ALLOWED = [
  { prefix: "sql/", idsOnly: true, reason: "settings defaults (AI-19)" },
  { prefix: "web/supabase/functions/x/safety_test.ts", idsOnly: false, reason: "asserts no model names" },
];

test("with no owner-approved allow-list, a model id fails in every path", () => {
  assert.deepEqual(ALLOWED_PATHS, []);
  for (const file of ["sql/zella_new.sql", "tests/a/b_test.sql", "n8n/src/x.js", "web/src/x.js"]) {
    const r = checkAddedLines(diff(file, 7, [`  ('voice_llm_model', '"${SONNET_ID}"'::jsonb)`]));
    assert.equal(r.errors.length, 1, file);
    assert.match(r.errors[0], new RegExp(file.replace(/[./]/g, "\\$&") + ":7"));
  }
});

test("an allowed path turns a model id into a note, not an error", () => {
  const r = checkAddedLines(diff("sql/zella_new.sql", 7, [`  ('voice_llm_model', '"${SONNET_ID}"'::jsonb)`]), { allowed: SAMPLE_ALLOWED });
  assert.deepEqual(r.errors, []);
  assert.equal(r.notes.length, 1);
  assert.match(r.notes[0], /sql\/zella_new\.sql:7/);
  assert.match(r.notes[0], /settings defaults/);
});

test("a product name in prose still fails inside an ids-only allowed path", () => {
  const r = checkAddedLines(diff("sql/zella_new.sql", 1, [`-- the receptionist runs on ${OPUS}`]), { allowed: SAMPLE_ALLOWED });
  assert.equal(r.errors.length, 1);
});

test("an allowed file that is not ids-only allows names too, and only that exact file", () => {
  const line = [`assert(!/${GM.toLowerCase()}/i.test(words))`];
  assert.equal(checkAddedLines(diff("web/supabase/functions/x/safety_test.ts", 3, line), { allowed: SAMPLE_ALLOWED }).errors.length, 0);
  assert.equal(checkAddedLines(diff("web/supabase/functions/x/safety_test.ts.bak", 3, line), { allowed: SAMPLE_ALLOWED }).errors.length, 1);
});

test("model ids outside the allowed paths fail", () => {
  const r = checkAddedLines(diff("web/src/x.js", 1, [`const m = "${SONNET_ID}";`]), { allowed: SAMPLE_ALLOWED });
  assert.equal(r.errors.length, 1);
});

test("no hits gives no errors, warnings or notes", () => {
  const r = checkAddedLines(diff("web/src/x.js", 1, [`// ${C} Code helped; see https://claude.ai/code`]));
  assert.deepEqual(r, { errors: [], notes: [] });
  const c = checkCommits([{ sha: "a".repeat(40), date: "2027-01-01T00:00:00Z",
    message: `fix: thing\n\nCo-Authored-By: ${C} <noreply@anthropic.com>\nClaude-Session: https://claude.ai/code/session_x` }]);
  assert.deepEqual(c, { errors: [], warnings: [] });
  assert.deepEqual(checkPrText({ title: "Block AI model names in PRs", body: `Generated with [${C} Code](https://claude.com/claude-code)` }), []);
});

test("the cutoff is a fixed UTC time", () => {
  assert.equal(COMMIT_CUTOFF, "2026-12-06T00:00:00Z");
});

test("a commit message after the cutoff fails with the commit and the word", () => {
  const sha = "b".repeat(40);
  const r = checkCommits([{ sha, date: "2026-12-06T00:00:01Z", message: `feat: x\n\nCo-Authored-By: ${OPUS} 5.5 <noreply@anthropic.com>` }]);
  assert.equal(r.warnings.length, 0);
  assert.equal(r.errors.length, 1);
  assert.ok(r.errors[0].includes(sha.slice(0, 12)), r.errors[0]);
  assert.ok(r.errors[0].includes(`"${OPUS}"`), r.errors[0]);
  assert.match(r.errors[0], /amend|new commit|squash/i);
});

test("the same commit message before the cutoff only warns", () => {
  const r = checkCommits([{ sha: "c".repeat(40), date: "2026-12-04T10:00:00+01:00", message: `feat: x\n\nCo-Authored-By: ${OPUS} 5.5 <noreply@anthropic.com>` }]);
  assert.equal(r.errors.length, 0);
  assert.equal(r.warnings.length, 1);
  assert.match(r.warnings[0], /squash/i);
});

test("a commit with an unreadable date is treated as after the cutoff", () => {
  const r = checkCommits([{ sha: "d".repeat(40), date: "not a date", message: G5 }]);
  assert.equal(r.errors.length, 1);
});

test("the PR title and body fail on a hit and say which one", () => {
  const errs = checkPrText({ title: `Tune prompts for ${G4O}`, body: `line one\nwe compared ${LL}` });
  assert.equal(errs.length, 2);
  assert.match(errs[0], /title/i);
  assert.match(errs[1], /body.*line 2/i);
  assert.deepEqual(checkPrText({}), []);
});

// CodeAnt nitpick (PR #279): a name split over two lines of the PR body ("Claude" at the end of one, the family at the
// start of the next) is one name; the body is checked whole and the hit names the line it starts on.
test("a model name split across two lines of the PR body still fails", () => {
  const errs = checkPrText({ body: `intro\nwe used ${C}\n${"Op" + "us"} for this` });
  assert.equal(errs.length, 1);
  assert.match(errs[0], /PR body line 2:/);
});

// CodeAnt (PR #279): a commit message may contain any byte git allows, including the separators a single git log
// output would be split on; each commit is read on its own, so nothing after such a byte escapes the check.
test("readCommits reads each message whole, separator bytes and all", () => {
  const msg = `Fix\x1e\x1fthen ${OPUS} in the body\n`;
  const run = (args) => {
    if (args[0] === "rev-list") return "aaa111\nbbb222\n";
    const sha = args[args.length - 1];
    if (args.includes("--format=%cI")) return sha === "aaa111" ? "2026-12-07T10:00:00+00:00\n" : "2026-12-07T11:00:00+00:00\n";
    if (args.includes("--format=%B")) return sha === "aaa111" ? msg : "Clean message\n";
    throw new Error(`unexpected git ${args.join(" ")}`);
  };
  const commits = readCommits("base", run);
  assert.deepEqual(commits.map((c) => c.sha), ["aaa111", "bbb222"]);
  assert.equal(commits[0].message, msg);
  assert.equal(checkCommits(commits).errors.length, 1);
});

// CodeAnt (PR #279): every GPT version and the reasoning ("o") series are model names too. A bare o1 is left alone (it is
// also a diagram node or a variable name, as in docs/PAYMENTS_ARCHITECTURE.md); written as the model (with its suffix,
// or after OpenAI) it is caught.
test("GPT of any version and the o series written as models are found", () => {
  const G35 = "GP" + "T-3.5-turbo", G3 = "gp" + "t-3", CG = "Chat" + "GPT";
  const O3M = "o" + "3-mini", O1P = "o" + "1-preview", OAI = "Open" + "AI o" + "1";
  assert.deepEqual(words(`use ${G35} or ${G3} here`), [G35, G3]);
  assert.deepEqual(words(`ask ${CG}`), [CG]);
  assert.deepEqual(words(`model ${O3M} and ${O1P}`), [O3M, O1P]);
  assert.deepEqual(words(`the ${OAI} model`), [OAI]);
  assert.deepEqual(words("o1[Start plan] o2 & o3 --> api"), [], "diagram ids and bare words are not model names");
});

// CodeAnt (PR #279): a commit's date is set by whoever commits, so a backdated commit message only warns (owner
// decision D-186). What the commit adds is still checked line by line, whatever its date: a model name it adds fails.
test("a backdated commit can only soften its message, never the lines it adds", () => {
  const msg = `Add ${G4O} support`;
  const { errors, warnings } = checkCommits([{ sha: "b".repeat(40), date: "2020-01-01T00:00:00Z", message: msg }]);
  assert.equal(errors.length, 0); assert.equal(warnings.length, 1, "the backdated message warns, as D-186 decided");
  const added = checkAddedLines(diff("src/a.js", 1, [`const model = "${G4O}";`]));
  assert.ok(added.errors.length >= 1, "the line the backdated commit adds still fails");
});

// CodeAnt (PR #279, P1): a name split over two added lines ("Claude" at the end of one, the family at the start of the
// next) is one name. Consecutive added lines of a file are checked together; the error names the line it starts on.
test("a model name split across two added lines still fails, once, on the line it starts on", () => {
  const r = checkAddedLines(diff("docs/z.md", 20, ["intro", `we used ${C}`, `${"Op" + "us"} for this`]));
  assert.equal(r.errors.length, 1, r.errors.join("\n"));
  assert.match(r.errors[0], /docs\/z\.md:21:/);
  const id = checkAddedLines(diff("sql/z.sql", 5, ["select 'clau" + "de-", "son" + "net-5';"]));
  assert.equal(id.errors.length, 1, "an id broken over two lines is still found");
  assert.match(id.errors[0], /sql\/z\.sql:5:/);
});

test("a name on one line is reported once, even when it is checked with the lines around it", () => {
  const r = checkAddedLines(diff("docs/z.md", 1, ["a", `uses ${G4O} here`, "b"]));
  assert.equal(r.errors.length, 1);
  assert.match(r.errors[0], /docs\/z\.md:2:/);
});

test("lines that are not next to each other, or are in different files, are not joined", () => {
  const gap = diff("docs/z.md", 1, [`we used ${C}`]).replace(/\n$/, "") + "\n" +
    "@@ -9,0 +10 @@\n+" + "Op" + "us here\n";
  assert.equal(checkAddedLines(gap).errors.length, 0, "line 1 and line 10 are not one name");
  const two = diff("docs/a.md", 1, [`we used ${C}`]) + diff("docs/b.md", 2, ["Op" + "us here"]);
  assert.equal(checkAddedLines(two).errors.length, 0, "the end of one file and the start of the next are not one name");
});

// CodeAnt nitpick (PR #279, 8a78994a): a name completed across an added line and an unchanged one next to it (the PR
// adds "Claude" at the end of a line just above an old line that starts with the family) is found: the diff is read
// with its context lines, and a name counts when any line it spans was added. A name wholly in unchanged lines isn't
// the PR's and is not reported.
function ctxDiff(file, start, rows) {   // rows: [" text"] unchanged, ["+text"] added, in new-file order
  const added = rows.filter((r) => r[0] === "+").length;
  const kept = rows.length - added;
  return [`diff --git a/${file} b/${file}`, "index 1111111..2222222 100644", `--- a/${file}`, `+++ b/${file}`,
    `@@ -${start},${kept} +${start},${rows.length} @@`, ...rows].join("\n") + "\n";
}
test("a name completed across an added line and the unchanged line after it fails, on the line it starts on", () => {
  const r = checkAddedLines(ctxDiff("docs/a.md", 10, [" intro", `+tuned for ${C}`, " " + "Op" + "us 5 and more"]));
  assert.equal(r.errors.length, 1, r.errors.join("\n"));
  assert.match(r.errors[0], /^docs\/a\.md:11: /);
});
test("a name completed across an unchanged line and the added line after it fails too", () => {
  const r = checkAddedLines(ctxDiff("docs/b.md", 3, [` old text ends with ${C}`, "+" + "Op" + "us 5 is new here"]));
  assert.equal(r.errors.length, 1, r.errors.join("\n"));
  assert.match(r.errors[0], /^docs\/b\.md:3: /);
});
test("a name wholly in unchanged lines is not the pull request's and is not reported", () => {
  const r = checkAddedLines(ctxDiff("docs/c.md", 1, [` an old ${OPUS} mention`, "+plain new words", " more old text"]));
  assert.equal(r.errors.length, 0, r.errors.join("\n"));
});

// CodeAnt round 3 on #279 (check-model-names.mjs:23): a GPT name split over two added lines, "GPT-" at the end of one
// and the version at the start of the next, is one name; so is one split before the hyphen or with no hyphen
test("a GPT name split across two added lines still fails, on the line it starts on", () => {
  for (const [a, b] of [[`we used ${"GP" + "T-"}`, "5 for this"], [`we used ${"GP" + "T"}`, "-4o here"], [`we used ${"gp" + "t"}`, "5 here"]]) {
    const r = checkAddedLines(diff("docs/z.md", 10, ["intro", a, b]));
    assert.equal(r.errors.length, 1, `${a} | ${b}: ${r.errors.join("\n")}`);
    assert.match(r.errors[0], /docs\/z\.md:11:/);
  }
  // a line ending in the bare letters and a next line starting with a number that isn't a version stays clean
  assert.deepEqual(words("the GPU\n5 cores"), []);
});

// CodeAnt Major on #279 (check-model-names.mjs:27): the reasoning series split over two added lines is one name too:
// the company's name at the end of one line and the model at the start of the next, or the model and its suffix on
// either side of the line break, before or after the hyphen
test("a reasoning-series name split across two added lines still fails, on the line it starts on", () => {
  const co = "Open" + "AI", m = "o" + "1";
  for (const [a, b] of [[`we tried ${co}`, `${m} for this`], [`we tried ${m}-`, "mini here"], [`we tried ${m}`, "-mini here"]]) {
    const r = checkAddedLines(diff("docs/z.md", 10, ["intro", a, b]));
    assert.equal(r.errors.length, 1, `${a} | ${b}: ${r.errors.join("\n")}`);
    assert.match(r.errors[0], /docs\/z\.md:11:/);
  }
  // a bare letter and digit at a line end, and a next line starting with an ordinary word, stays clean
  assert.deepEqual(words(`step ${m}\nminimal`), []);
});

// CodeAnt nitpick on #279 (0874c03e, check-model-names.mjs:30): a name split inside the word itself over two added
// lines ("Gem" at the end of one, "ini" at the start of the next) is one name too: each run is also read with its line
// breaks taken out, and a name found only that way is reported once, on the line it starts on
test("a model name split inside the word across two added lines still fails, once, on the line it starts on", () => {
  for (const [a, b] of [["we used Gem", "ini for this"], ["we used Lla", "ma 3 here"], [`we used ${C} Son`, "net here"],
    ["we used gemi", "ni-2.5 here"], ["we used G", "PT-4o here"]]) {
    const r = checkAddedLines(diff("docs/z.md", 10, ["intro", a, b]));
    assert.equal(r.errors.length, 1, `${a} | ${b}: ${r.errors.join("\n")}`);
    assert.match(r.errors[0], /docs\/z\.md:11:/);
  }
  // a name split at a separator is still reported once, not again from the joined reading
  const g = checkAddedLines(diff("docs/z.md", 10, ["intro", "we used " + "gem" + "ini-", "2.5 here"]));
  assert.equal(g.errors.length, 1, g.errors.join("\n"));
  // ordinary words on either side of a line break stay clean
  assert.equal(checkAddedLines(diff("docs/z.md", 1, ["the GPU", "5 cores", "step o1", "minimal"])).errors.length, 0);
});

// reviewer on #279 (9 Dec): a CRLF line break around the suffix's hyphen is one break too (text with Windows endings)
test("a reasoning-series name split at its hyphen by a CRLF break is found", () => {
  const m = "o" + "1";
  assert.equal(words(`we tried ${m}-\r\nmini here`).length, 1);
  assert.equal(words(`we tried ${m}\r\n-mini here`).length, 1);
  assert.deepEqual(words(`step ${m}\r\nminimal`), []);
});

// CodeAnt round 3 on #279 (check-model-names.mjs:47): the claude.ai and claude.com mask is anchored on a host
// boundary, so a host that only ends in those letters (notclaude.com) is not masked and a name in its path is found
test("the URL mask covers claude.ai and claude.com hosts only, never a host that merely ends in them", () => {
  const path = "clau" + "de-son" + "net-5";
  assert.deepEqual(words(`see https://notclaude.com/${path}`), [path]);
  assert.deepEqual(words(`see notclaude.ai/${path}`), [path]);
  assert.deepEqual(words(`see https://x-claude.com/${path}`), [path]);
  // the real hosts, and their subdomains, stay masked
  assert.deepEqual(words(`see https://claude.ai/code/${path}`), []);
  assert.deepEqual(words(`see docs.claude.com/${path}`), []);
  assert.deepEqual(words(`(claude.com/${path})`), []);
});

// CodeAnt round 5 on #279 (model-names.yml): a pull request could delete or rewrite the guard step while keeping the
// job, since a pull_request workflow runs the pull request's own copy. The check runs on pull_request_target, so GitHub
// runs the base branch's workflow; the base is checked out as the code that runs, the pull request's head only as data
// in its own folder (never installed, never run: no npm, no node --test of its files, no script of its own), and the
// base branch's checker reads `git diff base...head` there. Read only: contents: read, no credentials kept.
test("the workflow runs the base branch's copy and only reads the pull request's files", async () => {
  const { readFileSync } = await import("node:fs");
  const yml = readFileSync(new URL("../.github/workflows/model-names.yml", import.meta.url), "utf8");
  const code = yml.split("\n").filter((l) => !/^\s*#/.test(l)).join("\n");   // comments aside
  assert.match(code, /^on:\n  pull_request_target:\n    types: \[opened, synchronize, reopened, edited\]$/m);
  assert.doesNotMatch(code, /^  pull_request:/m, "no pull_request trigger (it runs the pull request's own workflow)");
  assert.match(code, /^permissions:\n  contents: read$/m);
  assert.doesNotMatch(code, /write/, "no write permission anywhere");
  // two checkouts: the base (the code that runs), then the head as data in its own folder; neither keeps credentials
  const checkouts = code.split("- uses: actions/checkout@").slice(1);
  assert.equal(checkouts.length, 2);
  assert.match(checkouts[0], /ref: \$\{\{ github\.event\.pull_request\.base\.sha \}\}/);
  assert.match(checkouts[0], /path: base\b/);
  assert.match(checkouts[1], /ref: \$\{\{ github\.event\.pull_request\.head\.sha \}\}/);
  assert.match(checkouts[1], /path: pr\b/);
  for (const c of checkouts) assert.match(c, /persist-credentials: false/);
  // nothing of the pull request's is run: no install, no test run, no script from pr/
  assert.doesNotMatch(code, /npm |npx |yarn |pnpm |node --test|bash pr\/|sh pr\/|\.\/pr\/|node pr\//);
  assert.doesNotMatch(code, /cp pr\/|pr\/scripts/);
  // the base branch's checker, by its path in base/, run against the pull request's diff in pr/
  assert.match(code, /working-directory: pr\n/);
  assert.match(code, /node "\$GITHUB_WORKSPACE\/base\/scripts\/check-model-names\.mjs" --base "\$BASE_SHA"/);
  // untrusted text only through the environment, never put into the script
  assert.doesNotMatch(code, /run: \|[\s\S]*\$\{\{ github\.event\.pull_request\.(title|body)/);
});

// Reviewer P2 on #279 (6efac6c1): the checker runs git diff in the pull request's checkout, so the pull request's own
// .gitattributes applies. A "* -diff" line, or a NUL byte in a file, made git print "Binary files differ" for every
// added line and the checker saw nothing. The diff is read with --text and --no-textconv: each case fails the check.
test("a pull request can't hide added lines from the check with .gitattributes or a NUL byte", async () => {
  const { mkdtempSync, writeFileSync, rmSync } = await import("node:fs");
  const { tmpdir } = await import("node:os");
  const { join } = await import("node:path");
  const { execFileSync, spawnSync } = await import("node:child_process");
  const script = new URL("./check-model-names.mjs", import.meta.url).pathname;
  const name = "GP" + "T-4o";
  for (const [label, files] of [
    ["a .gitattributes line '* -diff'", { ".gitattributes": "* -diff\n", "docs/notes.md": `we use ${name} here\n` }],
    ["a file with a NUL byte", { "docs/notes.md": `we use ${name} here\n\0\n` }],
    ["a .gitattributes text conversion", { ".gitattributes": "*.md diff=hide\n", "docs/notes.md": `we use ${name} here\n` }],
  ]) {
    const dir = mkdtempSync(join(tmpdir(), "zv-model-names-"));
    try {
      const g = (...a) => execFileSync("git", a, { cwd: dir, encoding: "utf8", env: { ...process.env, GIT_CONFIG_NOSYSTEM: "1", HOME: dir,
        GIT_AUTHOR_NAME: "Test", GIT_AUTHOR_EMAIL: "test@example.com", GIT_COMMITTER_NAME: "Test", GIT_COMMITTER_EMAIL: "test@example.com" } });
      g("init", "-q", "-b", "main");
      // a text conversion the checkout's own config defines (as a pull request can't, but a runner might)
      g("config", "diff.hide.textconv", "true");
      writeFileSync(join(dir, "README.md"), "base\n");
      g("add", "-A"); g("commit", "-q", "-m", "base");
      const base = g("rev-parse", "HEAD").trim();
      execFileSync("mkdir", ["-p", join(dir, "docs")]);
      for (const [f, body] of Object.entries(files)) writeFileSync(join(dir, f), body);
      g("add", "-A"); g("commit", "-q", "-m", "change");
      const r = spawnSync(process.execPath, [script, "--base", base], { cwd: dir, encoding: "utf8", env: { ...process.env, GITHUB_ACTIONS: "", PR_TITLE: "", PR_BODY: "" } });
      assert.equal(r.status, 1, `${label}: the check must fail\n${r.stdout}${r.stderr}`);
      assert.match(r.stdout, /docs\/notes\.md:1:/, `${label}: the added line is reported\n${r.stdout}`);
    } finally { rmSync(dir, { recursive: true, force: true }); }
  }
});

// Owner, 20 Dec 2026: no co-author line naming Claude or Anthropic in commits either. Commits dated before the
// co-author cutoff only warn (pushed history can't be rewritten, REL-6); later ones fail.
test("a co-author line naming Claude or Anthropic fails after the cutoff, warns before it", async () => {
  const { checkCoAuthors, COAUTHOR_CUTOFF } = await import("./check-model-names.mjs");
  const after = { sha: "a".repeat(40), date: "2026-12-21T10:00:00Z", message: "Fix the page\n\nCo-Authored-By: Claude <noreply@anthropic.com>" };
  const before = { ...after, date: "2026-12-19T10:00:00Z" };
  const other = { ...after, message: "Fix\n\nCo-authored-by: Jane Doe <jane@example.com>" };
  const r = checkCoAuthors([after, before, other]);
  assert.equal(r.errors.length, 1);
  assert.match(r.errors[0], /co-author/i);
  assert.equal(r.warnings.length, 1);
  assert.ok(Date.parse(COAUTHOR_CUTOFF) > Date.parse("2026-12-20T00:00:00Z"));
  assert.equal(checkCoAuthors([{ ...after, message: "Fix\n\nco-authored-by: someone <x@anthropic.com>" }]).errors.length, 1);
});

// CodeAnt on #279 (20 Dec): a version written straight after the Meta name (the name, then "3" or "3.1") is a model name too;
// "llamas" and "Ollama" stay clean
test("a Meta model name with its version attached is found", () => {
  const ll = "lla" + "ma";
  assert.deepEqual(words(`we used ${ll}3 and ${ll}3.1-8b`), [`${ll}3`, `${ll}3.1-8b`]);
  assert.deepEqual(words(`${LL} 3 and ${LL}-2`), [LL, `${LL}-2`]);
  assert.deepEqual(words("Ollama and llamas"), []);
});

// CodeAnt on #279 (20 Dec): a commit message and the PR body get the same joined reading as added lines, so a name split
// inside the word over two lines ("Clau" at the end of one, "de Opus" at the start of the next) is found, once
test("a name split inside the word over two lines of a commit message or the PR body still fails, once", () => {
  const split = `feat: x\n\nwe used Clau\n${"de Op" + "us"} here`;
  const c = checkCommits([{ sha: "e".repeat(40), date: "2026-12-20T00:00:00Z", message: split }]);
  assert.equal(c.errors.length, 1, c.errors.join("\n"));
  assert.ok(c.errors[0].includes(`"${OPUS}"`), c.errors[0]);
  const p = checkPrText({ body: `intro\nwe used Gem\nini for this` });
  assert.equal(p.length, 1, p.join("\n"));
  assert.match(p[0], /PR body line 2:/);
  // a name on one line is still reported once
  assert.equal(checkPrText({ body: `intro\nwe used ${GM}\nok` }).length, 1);
  assert.equal(checkCommits([{ sha: "f".repeat(40), date: "2026-12-20T00:00:00Z", message: `x\n${OPUS}\ny` }]).errors.length, 1);
});

// CodeAnt on #279 (20 Dec): a co-author name wrapped over two lines ("Clau" at the end of one, "de" at the start of
// the next) is still refused
test("a co-author line whose name is wrapped over two lines is still refused", async () => {
  const { checkCoAuthors } = await import("./check-model-names.mjs");
  const base = { sha: "a".repeat(40), date: "2026-12-21T10:00:00Z" };
  assert.equal(checkCoAuthors([{ ...base, message: "Fix\n\nCo-Authored-By: Clau\nde <noreply@example.com>" }]).errors.length, 1);
  assert.equal(checkCoAuthors([{ ...base, message: "Fix\n\nCo-Authored-By: Jane <j@anthro\npic.com>" }]).errors.length, 1);
  // a co-author line for someone else, with any next line, stays clean
  assert.equal(checkCoAuthors([{ ...base, message: "Fix\n\nCo-authored-by: Jane Doe <jane@example.com>\nSigned-off-by: Jane" }]).errors.length, 0);
  // a complete co-author line (its address closed) is never joined to the session line after it
  assert.equal(checkCoAuthors([{ ...base, message: "Fix\n\nCo-authored-by: Jane Doe <jane@example.com>\nClaude-Session: https://claude.ai/code/x" }]).errors.length, 0);
});

// CodeAnt on #279 (20 Dec): claude.ai or claude.com inside another host's path is not that host, so the mask never
// starts there and a model name after it is still found
test("claude.ai in another host's path doesn't hide a model name", () => {
  assert.deepEqual(words("see example.com/claude.ai/" + SONNET_ID), [SONNET_ID]);
  assert.deepEqual(words("see https://example.com/claude.com/" + SONNET_ID + " ok"), [SONNET_ID]);
  // the real hosts stay masked, with or without a scheme
  assert.deepEqual(words("see https://claude.ai/x/" + SONNET_ID), []);
  assert.deepEqual(words("(claude.ai/x/" + SONNET_ID + ")"), []);
});

// CodeAnt on #279 (20 Dec, round 5): claude.ai as a query value or after any other character of another URL is not
// that host either; only a URL that starts the text, or follows a space or an opening bracket or quote, is masked
test("claude.ai as another URL's query value doesn't hide a model name", () => {
  assert.deepEqual(words("see example.com/?u=claude.ai/" + G4O), [G4O]);
  assert.deepEqual(words("see example.com/a#claude.com/" + G4O), [G4O]);
  assert.deepEqual(words("[x](https://claude.ai/" + G4O + ")"), []);
  assert.deepEqual(words('"claude.ai/' + G4O + '"'), []);
  assert.deepEqual(words("claude.ai/" + G4O), []);
});

// CodeAnt on #279 (20 Dec, round 5): a co-author name wrapped over three lines, or continued on a line that starts
// with a space, is still refused
test("a co-author name wrapped over three lines or on an indented line is still refused", async () => {
  const { checkCoAuthors } = await import("./check-model-names.mjs");
  const base = { sha: "a".repeat(40), date: "2026-12-21T10:00:00Z" };
  assert.equal(checkCoAuthors([{ ...base, message: "Fix\n\nCo-Authored-By: Cl\nau\nde <n@example.com>" }]).errors.length, 1);
  assert.equal(checkCoAuthors([{ ...base, message: "Fix\n\nCo-Authored-By: Clau\n de <n@example.com>" }]).errors.length, 1);
  assert.equal(checkCoAuthors([{ ...base, message: "Fix\n\nCo-Authored-By: Jane <j@anth\n ro\n pic.com>" }]).errors.length, 1);
  // a complete line is still never joined to what follows
  assert.equal(checkCoAuthors([{ ...base, message: "Fix\n\nCo-authored-by: Jane <j@example.com>\nClaude-Session: x" }]).errors.length, 0);
});

// CodeAnt on #279 (20 Dec, round 6): a version written straight after the family, an underscore before a version,
// and a name wrapped over any number of continuation lines are all still found
test("attached versions and underscores are found", () => {
  const op = "Op" + "us";
  assert.deepEqual(words(`${C} ${op}4 here`), [`${C} ${op}4`]);
  assert.deepEqual(words(`${C} ${op}4.5 here`), [`${C} ${op}4.5`]);
  assert.deepEqual(words("gp" + "t_4o here"), ["gp" + "t_4o"]);
  assert.deepEqual(words(GM + "2.5 and " + "gem" + "ini_2.5"), [GM + "2.5", "gem" + "ini_2.5"]);
  // ordinary words stay clean
  assert.deepEqual(words("Ollama and llamas and Geminid and opuses"), []);
});

test("a co-author name wrapped over many lines is still refused", async () => {
  const { checkCoAuthors } = await import("./check-model-names.mjs");
  const base = { sha: "a".repeat(40), date: "2026-12-21T10:00:00Z" };
  assert.equal(checkCoAuthors([{ ...base, message: "Fix\n\nCo-authored-by: C\nl\na\nu\nde <n@example.com>" }]).errors.length, 1);
  // a new trailer or a blank line ends the co-author line
  assert.equal(checkCoAuthors([{ ...base, message: "Fix\n\nCo-authored-by: Jane\n\nClaude-Session: x" }]).errors.length, 0);
  assert.equal(checkCoAuthors([{ ...base, message: "Fix\n\nCo-authored-by: Jane\nClaude-Session: x" }]).errors.length, 0);
});

// CodeAnt on #279 (21 Dec, round 7): the name written with spaces around its hyphen or as two words is found, and
// claude.ai after ";" or "," inside another URL hides nothing
test("spaced names are found; claude.ai after ; or , inside another URL is not masked", () => {
  const g = "GP" + "T";
  assert.deepEqual(words(`we used ${g} - 4o here`), [`${g} - 4o`]);
  assert.deepEqual(words("we used Chat " + g + " here"), ["Chat " + g]);
  assert.deepEqual(words("see example.com/?u=1;claude.ai/" + G4O), [G4O]);
  assert.deepEqual(words("see example.com/?u=1,claude.ai/" + G4O), [G4O]);
  // ordinary words stay clean
  assert.deepEqual(words("the GPU - 5 cores; chat groups"), []);
});
