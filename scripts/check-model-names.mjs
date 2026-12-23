#!/usr/bin/env node
// Zella Voice check for REL-11: no AI model names in commits, code, docs or pull requests.
// It checks only what a pull request adds:
//   1. every line the PR adds, in every changed file (untouched old lines are not checked); added lines next to each
//      other are checked together, so a name split over two of them is found, even inside the word;
//   2. the PR's commit messages (read the same two ways, so a split name is found): dated after COMMIT_CUTOFF they fail, dated before it they only warn, because
//      commits already pushed can't be rewritten (no force-push, REL-6); squash merge keeps them out of main;
//   3. the PR title and body, read from the PR_TITLE and PR_BODY environment variables when set.
// Plain "Claude", "Claude Code", claude.ai and claude.com URLs are never flagged as model names. A co-author line
// naming Claude or Anthropic is refused in commits by its own check (checkCoAuthors; owner, 20 Dec 2026).
// Usage: node scripts/check-model-names.mjs [--base <ref>]   (default base: $BASE_SHA, else origin/main)
// Exit 1 when anything fails. Uses node and git only, no dependencies.
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";

// The one list of model names. Each entry is a family; the regex is matched case-insensitively against a line.
export const MODEL_NAME_PATTERNS = [
  // the Claude family names (Opus, Sonnet, Haiku, Fable) after "Claude", with an optional version between them,
  // written as words or as ids with hyphens and a version or date after them
  { family: "Claude model", regex: /\bclaude[\s_-]+(?:\d+(?:[.-]\d+)*[\s_-]+)?(?:opus|sonnet|haiku|fable)(?:\d+(?:\.\d+)*)?(?![a-z])(?:[-.][0-9a-z]+)*/gi },
  // GPT names and ids of any major version, with an optional minor version, "o" and suffixes such as "mini" or
  // "turbo", and the chat product's name (CodeAnt on #279: every version, not only four and five). Up to two hyphens or
  // spaces before the version, a line break among them, so a name split over two added lines is found (round 3)
  { family: "GPT model", regex: /\b(?:chat[\s_-]?gpt\b|gpt\s{0,2}[-_]?\s{0,2}\d+(?:\.\d+)?(?:o\b)?(?:-[0-9a-z]+)*)/gi },
  // the reasoning series ("o" and a digit) written as a model: with a suffix such as mini, pro or preview, or after the
  // company's name. A bare "o" and a digit is left alone: it is also a diagram node or a variable name (CodeAnt on #279)
  // One space or line break (CRLF included) may sit on either side of the suffix's hyphen, so a name split over two added lines is
  // found (CodeAnt Major on #279); the company's name already allows any spacing, a line break included
  { family: "OpenAI o model", regex: /\b(?:openai[\s_-]+o[1-9](?:-[0-9a-z]+)*|o[1-9](?:\r?\n|\s)?-(?:\r?\n|\s)?(?:mini|pro|preview|high|low)(?:-[0-9a-z]+)*)\b/gi },
  // a version may follow straight after the name or after an underscore (the name, then "2.5" or "_2.5"), but no letter may
  { family: "Google model", regex: /\bgemini(?:[-_.]?\d+(?:\.\d+)*)?(?![a-z])(?:[-_][0-9a-z.]+)*/gi },
  // a version may follow straight after the name (the name, then "3" or "3.1"; CodeAnt on #279), but no letter may,
  // so "llamas" stays clean
  { family: "Meta model", regex: /\bllama(?:[-.]?\d+(?:\.\d+)*)?(?![a-z])(?:-[0-9a-z]+)*/gi },
];

// Commit messages dated (committer date) before this time only warn; later ones fail. Chosen as the day after
// this check was proposed, so the open PRs that already carry an old trailer are not blocked by history.
export const COMMIT_CUTOFF = "2026-12-06T00:00:00Z";

// Paths where model names are allowed in added lines. Empty on purpose: REL-11 and CLAUDE.md ("No model IDs in
// commits, PRs, code or docs") allow no exception without the owner's written approval. An entry the owner approves
// looks like { prefix, idsOnly, reason }: prefix is one file, or a folder ending in "/"; idsOnly true allows only
// lowercase hyphenated ids (as stored in settings, AI-19), so a name in prose still fails. Allowed hits are printed
// as notes so a reviewer still sees them. Proposed entries are listed in the pull request that added this check.
export const ALLOWED_PATHS = [];

const FIX_LINE = 'Remove it, or write "the AI model" or the name of the setting that holds the model (REL-11, AI-19).';
const FIX_COMMIT = "If the commit is not pushed yet, fix it with git commit --amend. If it is pushed, don't force-push " +
  "(REL-6): move the work to a new branch with clean commit messages, or ask the owner to squash merge with a clean message.";

// claude.ai and claude.com URLs are allowed: blank them out (keeping columns) before matching. Anchored on a host
// boundary (nothing of a host name just before it), so a host that only ends in those letters, such as notclaude.com,
// is not masked (CodeAnt round 3 on #279). Only a URL that starts the text or follows a space, an opening bracket or
// quote, or a list or table mark is masked: one inside another URL (after "/", "=", "#", ";", "," and so on) is not
// (CodeAnt on #279, 20 and 21 Dec).
const CLAUDE_URL = /(?<=^|[\s(\[<{"'`|*])(?:https?:\/\/)?(?:[a-z0-9-]+\.)*claude\.(?:ai|com)(?=$|[/:?#\s)>\]"'`])[^\s)>\]"'`]*/gi;
const IS_ID = /^[a-z0-9]+(?:[-._][a-z0-9]+)+$/;

// Every model name in one piece of text: [{ word, column, family, isId }], in order.
export function findModelNames(text) {
  const clean = String(text ?? "").replace(CLAUDE_URL, (m) => " ".repeat(m.length));
  const hits = [];
  for (const { family, regex } of MODEL_NAME_PATTERNS) {
    for (const m of clean.matchAll(new RegExp(regex.source, regex.flags))) {
      hits.push({ word: m[0], column: m.index + 1, family, isId: IS_ID.test(m[0]) });
    }
  }
  return hits.sort((a, b) => a.column - b.column);
}

const unquote = (p) => (p.startsWith('"') && p.endsWith('"') ? p.slice(1, -1) : p);

// The lines a unified diff adds: [{ file, line, text }] with the line number in the new file.
export function parseAddedLines(diff) {
  return parseNewLines(diff).filter((l) => l.added).map(({ file, line, text }) => ({ file, line, text }));
}

// The new file's lines a unified diff shows, added and unchanged (its context): [{ file, line, text, added }].
export function parseNewLines(diff) {
  const out = [];
  let file = null;
  let oldLeft = 0;
  let newLeft = 0;
  let lineNo = 0;
  for (const raw of String(diff).split("\n")) {
    if (oldLeft > 0 || newLeft > 0) {
      if (raw.startsWith("\\")) continue;
      const kind = raw[0];
      const text = raw.slice(1);
      if (kind === "+") {
        if (file) out.push({ file, line: lineNo, text, added: true });
        lineNo++;
        newLeft--;
      } else if (kind === "-") {
        oldLeft--;
      } else {
        if (file) out.push({ file, line: lineNo, text, added: false });
        lineNo++;
        oldLeft--;
        newLeft--;
      }
      continue;
    }
    if (raw.startsWith("diff --git ")) file = null;
    else if (raw.startsWith("+++ ")) {
      const p = unquote(raw.slice(4).trim());
      file = p === "/dev/null" ? null : p.replace(/^b\//, "");
    } else {
      const h = /^@@ -\d+(?:,(\d+))? \+(\d+)(?:,(\d+))? @@/.exec(raw);
      if (h) {
        oldLeft = h[1] === undefined ? 1 : Number(h[1]);
        lineNo = Number(h[2]);
        newLeft = h[3] === undefined ? 1 : Number(h[3]);
      }
    }
  }
  return out;
}

function allowedReason(file, hit, allowed) {
  const entry = allowed.find((a) => (a.prefix.endsWith("/") ? file.startsWith(a.prefix) : file === a.prefix) && (!a.idsOnly || hit.isId));
  return entry ? entry.reason : null;
}

// Runs of the new file's lines that sit next to each other in the same file, added and unchanged (the diff's context):
// [{ file, line, text, added: [boolean per line] }], text joined with "\n". A name split over two lines ("Claude" at the
// end of one, the family at the start of the next) is one name, whether both lines were added (CodeAnt on #279) or one
// was added next to an unchanged one (CodeAnt nitpick on 8a78994a), so each run is checked whole.
function lineRuns(diff) {
  const runs = [];
  for (const a of parseNewLines(diff)) {
    const last = runs[runs.length - 1];
    if (last && last.file === a.file && last.line + last.added.length === a.line) {
      last.text += "\n" + a.text;
      last.added.push(a.added);
    } else runs.push({ file: a.file, line: a.line, text: a.text, added: [a.added] });
  }
  return runs.filter((r) => r.added.includes(true));
}

// Added lines of a diff: errors fail the check; notes are allowed hits a reviewer should still see. Each hit names the
// line it starts on.
// A run's hits: those in its text as written, then those found only once its line breaks are taken out (a name split
// inside the word, "Gem" at the end of one line and "ini" at the start of the next: CodeAnt nitpick on #279). Each hit
// gives the run's line index it starts and ends on; a joined hit that starts where a written one does is the same name.
function runHits(run) {
  const hits = [];
  const seen = new Set();
  for (const hit of findModelNames(run.text)) {
    const first = run.text.slice(0, hit.column - 1).split("\n").length - 1;
    const last = first + hit.word.split("\n").length - 1;
    seen.add(hit.column - 1);
    hits.push({ ...hit, first, last });
  }
  const raw = run.text.split("\n");
  const lines = raw.map((l) => l.replace(/\r$/, ""));
  const lineOf = [];   // for each character of the joined text: [its run line, its offset in run.text]
  let offset = 0;
  lines.forEach((l, i) => {
    for (let c = 0; c < l.length; c++) lineOf.push([i, offset + c]);
    offset += raw[i].length + 1;
  });
  for (const hit of findModelNames(lines.join(""))) {
    const [first, start] = lineOf[hit.column - 1];
    const [last] = lineOf[hit.column - 1 + hit.word.length - 1];
    if (first === last || seen.has(start)) continue;   // within one line, or already found as written
    seen.add(start);
    hits.push({ ...hit, first, last });
  }
  return hits;
}

export function checkAddedLines(diff, { allowed = ALLOWED_PATHS } = {}) {
  const errors = [];
  const notes = [];
  for (const run of lineRuns(diff)) {
    for (const hit of runHits(run)) {
      const { first, last } = hit;
      if (!run.added.slice(first, last + 1).includes(true)) continue;   // wholly in unchanged lines: not this PR's
      const line = run.line + first;
      const word = hit.word.replace(/\s+/g, " ");
      const reason = allowedReason(run.file, hit, allowed);
      if (reason) notes.push(`${run.file}:${line}: "${word}" is allowed in this path (${reason}).`);
      else errors.push(`${run.file}:${line}: found the AI model name "${word}". ${FIX_LINE}`);
    }
  }
  return { errors, notes };
}

// Commit messages: [{ sha, date, message }]. After the cutoff a hit fails; before it, it only warns.
export function checkCommits(commits, cutoff = COMMIT_CUTOFF) {
  const errors = [];
  const warnings = [];
  const cut = Date.parse(cutoff);
  for (const { sha, date, message } of commits) {
    // read like added lines: as written, then with the line breaks taken out (a name split inside the word, CodeAnt on #279)
    const hits = runHits({ text: String(message ?? "") });
    if (hits.length === 0) continue;
    const subject = String(message).split("\n")[0].slice(0, 72);
    const t = Date.parse(date);
    const before = Number.isFinite(t) && t < cut;
    const found = [...new Set(hits.map((h) => `"${h.word}"`))].join(", ");
    const head = `commit ${String(sha).slice(0, 12)} ("${subject}"): found the AI model name ${found} in the commit message.`;
    if (before) {
      warnings.push(`${head} It is dated before the cutoff ${cutoff}, so this is only a warning. Use squash merge with a clean message so it doesn't reach main.`);
    } else {
      errors.push(`${head} It is dated after the cutoff ${cutoff}, so it fails. ${FIX_COMMIT}`);
    }
  }
  return { errors, warnings };
}

// Owner, 20 Dec 2026: no co-author line naming Claude or Anthropic in a commit message either. Dated before
// COAUTHOR_CUTOFF only a warning (pushed history can't be rewritten, REL-6); after it, a failure.
export const COAUTHOR_CUTOFF = "2026-12-21T00:00:00Z";
const COAUTHOR = /^\s*co-authored-by:.*\b(?:claude|anthropic)\b/im;
// A co-author line with the lines that continue it (each without its leading spaces) until its address closes with ">",
// so a name wrapped over any number of lines reads whole (CodeAnt on #279)
function coAuthorLine(lines, i) {
  let text = lines[i];
  // no fixed limit: it stops at the closing ">", a blank line or the next trailer ("Name: value")
  for (let j = i + 1; j < lines.length && !/>\s*$/.test(text); j++) {
    if (!lines[j].trim() || /^\s*[A-Za-z][\w-]*:\s/.test(lines[j])) break;
    text += lines[j].replace(/^\s+/, "");
  }
  return text;
}
export function checkCoAuthors(commits, cutoff = COAUTHOR_CUTOFF) {
  const errors = [];
  const warnings = [];
  const cut = Date.parse(cutoff);
  for (const { sha, date, message } of commits) {
    // each co-author line is read with the lines that continue it (coAuthorLine), so a name wrapped over lines
    // ("Clau" at the end of one, "de" at the start of the next: CodeAnt on #279) is still found
    const lines = String(message ?? "").split(/\r?\n/);
    const m = lines.map((l, i) => (/^\s*co-authored-by:/i.test(l) ? coAuthorLine(lines, i).match(COAUTHOR) : null)).find(Boolean);
    if (!m) continue;
    const subject = String(message).split("\n")[0].slice(0, 72);
    const head = `commit ${String(sha).slice(0, 12)} ("${subject}"): has a co-author line naming Claude or Anthropic ("${m[0].trim()}").`;
    const t = Date.parse(date);
    if (Number.isFinite(t) && t < cut) warnings.push(`${head} It is dated before the cutoff ${cutoff}, so this is only a warning.`);
    else errors.push(`${head} The owner's rule (20 Dec 2026): no co-author line for Claude. ${FIX_COMMIT}`);
  }
  return { errors, warnings };
}

// PR title and body: any hit fails (both can be edited on the PR page). The body is checked whole, so a name split
// over two lines is still found; the error names the line the name starts on.
export function checkPrText({ title, body } = {}) {
  const errors = [];
  for (const hit of findModelNames(title)) {
    errors.push(`PR title: found the AI model name "${hit.word}". Edit the title to remove it (REL-11).`);
  }
  // read like added lines: as written, then with the line breaks taken out (a name split inside the word, CodeAnt on #279)
  for (const hit of runHits({ text: String(body ?? "") })) {
    errors.push(`PR body line ${hit.first + 1}: found the AI model name "${hit.word.replace(/\s+/g, " ")}". Edit the description to remove it (REL-11).`);
  }
  return errors;
}

const git = (args) => execFileSync("git", args, { encoding: "utf8", maxBuffer: 1 << 30 });

// The PR's commits, newest first: [{ sha, date, message }]. Each message is read on its own, whole, so no byte in it
// (a commit message may hold any separator a single git log output would be split on) can hide text from the check.
export function readCommits(base, run = git) {
  return run(["rev-list", `${base}..HEAD`]).split("\n").filter((sha) => /^[0-9a-f]+$/.test(sha)).map((sha) => ({
    sha,
    date: run(["show", "-s", "--format=%cI", sha]).trim(),
    message: run(["show", "-s", "--format=%B", sha]),
  }));
}

function main(argv) {
  const i = argv.indexOf("--base");
  const base = i >= 0 ? argv[i + 1] : process.env.BASE_SHA || "origin/main";
  const inCi = process.env.GITHUB_ACTIONS === "true";
  const say = (level, msg) => console.log(inCi ? `::${level}::${msg.replace(/%/g, "%25")}` : `${level}: ${msg}`);

  // --text and --no-textconv: the pull request's own .gitattributes ("* -diff", a diff driver) or a NUL byte in a file
  // must never turn its added lines into "Binary files differ" and hide them from the check (reviewer P2 on #279)
  const lines = checkAddedLines(git(["-c", "core.quotePath=false", "diff", "--text", "--no-textconv", "--unified=2", "--no-color", "--no-ext-diff", `${base}...HEAD`]));
  const commits = readCommits(base);
  const commitResult = checkCommits(commits);
  const coAuthors = checkCoAuthors(commits);
  const prErrors = checkPrText({ title: process.env.PR_TITLE, body: process.env.PR_BODY });

  for (const n of lines.notes) say("notice", n);
  for (const w of [...commitResult.warnings, ...coAuthors.warnings]) say("warning", w);
  const errors = [...lines.errors, ...commitResult.errors, ...coAuthors.errors, ...prErrors];
  for (const e of errors) say("error", e);
  const pr = process.env.PR_TITLE !== undefined || process.env.PR_BODY !== undefined ? "PR title and body" : "no PR title or body given";
  console.log(`Model name check (REL-11) against ${base}: ${commits.length} commits, ${pr}. ` +
    `${errors.length} errors, ${commitResult.warnings.length + coAuthors.warnings.length} warnings, ${lines.notes.length} allowed notes.`);
  return errors.length ? 1 : 0;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) process.exit(main(process.argv.slice(2)));
