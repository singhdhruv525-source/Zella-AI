// Finds test scripts that nothing runs. tests/run_all.sh runs each tests/<suite>/run.sh, and a script beside it runs only when a run.sh
// (or a script it reaches) names it. One that nobody names goes red unseen (24 Dec 2026: load and scale tests that applied a file
// production already had). Such a script is either named by its suite, or listed in standalone.txt with how it is run and why it stands alone.
//   node tests/not_run/find.mjs          prints each script nothing runs or lists, and each stale line of the list; exits 1 on any
//   node tests/not_run/find.mjs --db     prints the listed scripts tests/run_all.sh --solo runs (they need only the test server)
// A script counts as named when code outside a comment holds its folder and name, or, in the same folder, its name; or when a loop over
// the folder's *.sh stands there. A name put together from variables isn't seen: list that script, or write the name out.
import { readFileSync, existsSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { dirname, join, basename } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url)), REPO = join(HERE, "../..");
export const isScript = (f) => /^tests\/.+\.(sh|mjs|cjs|py|ts)$/.test(f);
export const isSuite = (f) => /^tests\/[^/]+\/run\.sh$/.test(f);
const code = (f, src) => f.endsWith(".json") ? src : src.split("\n").filter((l) => !/^\s*(#|\/\/)/.test(l)).join("\n").replace(/\s(#|\/\/) .*/g, "");
// every script name written in the code: with its folder (lib/x.sh), and alone when nothing but ./ or a variable stands before it ("$HERE/x.sh")
const names = (text) => {
  const out = new Set();
  for (const m of text.matchAll(/[\w.-]+(?:\/[\w.-]+)*/g)) {
    const p = m[0].split("/");
    if (p.length === 1 || p.at(-2) === "." || (p.length === 2 && text[m.index - 1] === "$")) out.add(p.at(-1));
    if (p.length > 1) out.add(p.slice(-2).join("/"));
  }
  return out; };

// the scripts reached from the roots; files: path -> source
export function reached(files, roots) {
  const seen = new Set(roots), todo = [...roots], scripts = Object.keys(files).filter(isScript).map((f) => ({ f, dir: dirname(f), base: basename(f), full: `${basename(dirname(f))}/${basename(f)}` }));
  while (todo.length) {
    const g = todo.pop(), text = code(g, files[g]), dir = dirname(g), loop = /\/\*\.sh\b/.test(text), said = names(text);
    for (const x of scripts) if (!seen.has(x.f) && (said.has(x.full) || (x.dir === dir && (said.has(x.base) || (loop && x.f.endsWith(".sh")))))) { seen.add(x.f); todo.push(x.f); }
  }
  return seen;
}
export const list = (text) => text.split("\n").filter((l) => l.trim() && !l.startsWith("#")).map((l) => { const [kind, file, why] = l.split(" ;; ").map((x) => x.trim()); return { kind, file, why }; });
export function check(files, roots, listed) {
  const run = reached(files, roots), out = [];
  const known = reached(files, listed.map((x) => x.file).filter((f) => files[f] !== undefined));   // what a listed script runs itself
  const folder = (x) => x.kind === "hand" && x.file.endsWith("/");   // everything a person runs there, but for its *.test.* and *_test.* files
  const inFolder = (f) => !/[._]test\./.test(f) && listed.some((x) => folder(x) && f.startsWith(x.file));
  for (const x of listed) {
    if (!["db", "hand", "part"].includes(x.kind) || !x.why) out.push(`standalone.txt: ${x.file}: write "db", "hand" or "part", the file and why`);
    if (folder(x)) { if (!Object.keys(files).some((f) => f.startsWith(x.file))) out.push(`standalone.txt: ${x.file} is not there`); }
    else if (files[x.file] === undefined) out.push(`standalone.txt: ${x.file} is not there`);
    else if (run.has(x.file)) out.push(`standalone.txt: ${x.file} is run by a suite now: take its line out`);
  }
  for (const f of Object.keys(files).filter(isScript).sort()) if (!run.has(f) && !known.has(f) && !inFolder(f)) out.push(`${f}: nothing runs it`);
  return out;
}
export function repo() {
  const files = {};
  for (const f of execFileSync("git", ["ls-files", "--cached", "--others", "--exclude-standard", "tests", "scripts", "web/package.json", ".github"], { cwd: REPO, encoding: "utf8" }).split("\n"))
    if (/\.(sh|mjs|cjs|py|ts|json|yml)$/.test(f) && existsSync(join(REPO, f))) files[f] = readFileSync(join(REPO, f), "utf8");
  const roots = Object.keys(files).filter((f) => isSuite(f) || f === "tests/run_all.sh" || f === "web/package.json" || f.startsWith(".github/"));
  return { files, roots, listed: list(readFileSync(join(HERE, "standalone.txt"), "utf8")) };
}
if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const r = repo();
  if (process.argv[2] === "--db") console.log(r.listed.filter((x) => x.kind === "db").map((x) => x.file.replace(/^tests\//, "")).join("\n"));
  else { const bad = check(r.files, r.roots, r.listed); console.log(bad.length ? bad.join("\n") : "every test script is run by a suite or listed"); process.exitCode = bad.length ? 1 : 0; }
}
