// Finds shell pipelines whose reader may stop before the writer is done, where the pipeline's result is used.
// With "set -o pipefail" the writer then ends with SIGPIPE (141) and the pipeline fails although the reader found what it looked for:
// "printf ... | grep -q x || missing" says "missing", and "... | grep -q bad && fail || pass" passes. It depends on timing and size, so it
// shows now and then on a busy machine (tests/lib/build_live.sh lost --until this way, 22 Dec 2026). Write it with a here-string
// instead: grep -q x <<< "$out", with the output read into a variable first.
//   node tests/early_exit/find.mjs [files]     default: every .sh of the repository; prints file:line and the pipeline, exits 1 on any
// Two rules, in every script (one without pipefail of its own can be sourced by one that has it):
//   1. a pipe into grep -q (also --quiet, --silent), wherever it stands: grep -q has nothing to give but its result
//   2. a pipe into another early reader (head, grep -m, sed ...q, awk ... exit) whose result is used: before && or ||, after if, while,
//      until or !, as the whole value of an assignment used that way, or as a command of its own under "set -e" with pipefail
// What it doesn't see: text run by eval, sh -c or ssh, and heredoc bodies. A function that ends in rule 2's pipe is not followed to its
// callers. A line that is safe on purpose goes in exceptions.txt with its reason.
import { readFileSync, existsSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url)), REPO = join(HERE, "../..");

// the script as nested lists of commands: [{ text, line, op, subs: [list, ...] }], op being what follows the command
function parse(src) {
  let i = 0, line = 1; const heredocs = [];
  const step = (n = 1) => { while (n-- > 0) { if (src[i] === "\n") line++; i++; } };
  const single = () => { step(); while (i < src.length && src[i] !== "'") step(); step(); };
  const ansi = () => { step(2); while (i < src.length && src[i] !== "'") step(src[i] === "\\" ? 2 : 1); step(); };
  const param = (cmd) => { // ${...}: quotes and substitutions inside count
    step(2);
    while (i < src.length && src[i] !== "}") inner(cmd, false);
    step();
  };
  const arith = () => { step(3); let d = 2; while (i < src.length && d > 0) { if (src[i] === "(") d++; if (src[i] === ")") d--; step(); } };
  function inner(cmd, quoted) { // one character, or one quoted or substituted piece
    const c = src[i];
    if (c === "\\") return step(2);
    if (!quoted && c === "$" && src[i + 1] === "'") return ansi();
    if (!quoted && c === "'") return single();
    if (c === "$" && src.startsWith("$((", i)) return arith();
    if (c === "$" && src[i + 1] === "(") { step(2); cmd.subs.push(list(")")); return; }
    if (c === "$" && src[i + 1] === "{") return param(cmd);
    if (c === "`") { step(); cmd.subs.push(list("`")); return; }
    if (!quoted && c === '"') { step(); while (i < src.length && src[i] !== '"') inner(cmd, true); return step(); }
    step();
  }
  function list(end) {
    const out = []; let cmd = null, start = 0;
    const open = () => { if (!cmd) { cmd = { line, op: "", subs: [], text: "" }; start = i; } };
    const close = (op) => { if (cmd) { cmd.text = src.slice(start, i).trim(); cmd.op = op; if (cmd.text) out.push(cmd); cmd = null; } else if (out.length && /^[|&]/.test(op) && !out.at(-1).op.match(/^[|&]/)) out.at(-1).op = op; };
    while (i < src.length) {
      const c = src[i], two = src.slice(i, i + 2);
      if (end && c === end) { close("end"); step(); return out; }
      if (c === "\n") {
        close("\n"); step();
        while (heredocs.length) { const h = heredocs.shift(); while (i < src.length) { const e = src.indexOf("\n", i), l = src.slice(i, e < 0 ? src.length : e); step(l.length + 1); if ((h.tabs ? l.replace(/^\t+/, "") : l) === h.word) break; } }
      } else if (c === "#" && (i === 0 || /[\s;(]/.test(src[i - 1]))) { while (i < src.length && src[i] !== "\n") step(); }
      else if (c === "\\" && src[i + 1] === "\n") step(2);
      else if (/\s/.test(c)) step();
      else if (two === "&&" || two === "||") { close(two); step(2); }
      else if (two === "|&") { close("|"); step(2); }
      else if (c === "|") { close("|"); step(); }
      else if (two === ";;") { close(";"); step(2); if (src[i] === "&") step(); }
      else if (c === ";") { close(";"); step(); }
      else if (c === "&") { close("&"); step(); }
      else { // one command, up to an operator
        open();
        if (src.startsWith("[[", i) && /\s/.test(src[i + 2])) { while (i < src.length && !(src.startsWith("]]", i) && /\s/.test(src[i - 1]))) inner(cmd, false); step(2); continue; }
        if (src.startsWith("((", i)) { step(-0); let d = 0; do { if (src[i] === "(") d++; if (src[i] === ")") d--; step(); } while (i < src.length && d > 0); continue; }
        if (c === "(") { // a subshell, a function's (), an array, or a case pattern's opening
          step(); cmd.subs.push(Object.assign(list(")"), { group: true })); continue;
        }
        if (c === ")") { close(";"); step(); continue; } // a case pattern
        if (src.startsWith("<<<", i)) { step(3); continue; }
        const h = /^<<(-?)\s*(\\?)(['"]?)([A-Za-z0-9_]+)\3/.exec(src.slice(i, i + 80));
        if (h) { heredocs.push({ word: h[4], tabs: h[1] === "-" }); step(h[0].length); continue; }
        if (/[<>]/.test(c) && src[i + 1] === "(") { step(2); cmd.subs.push(Object.assign(list(")"), { proc: true })); continue; }
        if (/[<>]/.test(c) && src[i + 1] === "&") { step(2); continue; }
        if (c === "&" || (c === "&" && src[i + 1] === ">")) { step(); continue; }
        inner(cmd, false);
      }
    }
    close("end"); return out;
  }
  return list("");
}

const KEY = /^(?:(?:if|elif|while|until|!|then|do|else|\{|time)\s+)+/, bare = (t) => t.replace(KEY, "").replace(/^(?:\w+\(\)\s*\{\s*)/, "").replace(KEY, "");
const words = (t) => bare(t).replace(/^(?:[A-Za-z_]\w*=\S*\s+)*/, "").replace(/^(?:command|env|LC_ALL=C)\s+/, "").replace(/^(?:[A-Za-z_]\w*=\S*\s+)*/, "");
const quiet = (t) => /^[ef]?grep\b/.test(words(t)) && /^[ef]?grep(?:\s+(?:-[A-Za-z]+(?:\s+\d+)?|--[a-z-]+(?:=\S+)?))*?\s+(?:-[A-Za-z]*q|--quiet|--silent)/.test(words(t));
const early = (t) => { const w = words(t);
  return /^head\b/.test(w) || /^[ef]?grep(?:\s+-[A-Za-z]+(?:\s+\d+)?)*?\s+-[A-Za-z]*m\s*\d/.test(w) || /^sed\b.*?(?:^|[\s'";{}/\d$])q\d*\s*(?:['"};]|$)/.test(w) || /^awk\b.*\bexit\b/s.test(w); };
const assignOnly = (t) => /^(?:[A-Za-z_]\w*(?:\[[^\]]*\])?\+?=)/.test(bare(t)) && !/^\w+\+?=\S*\s+[^\s=]+(\s|$)/.test(bare(t).replace(/\$\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)/gs, "X").replace(/"[^"]*"|'[^']*'/gs, "X"));

export function find(src) {
  const found = [], strict = /^\s*set\s+-[a-z]*e[a-z]*\b/m.test(src) && /pipefail/.test(src);
  const walk = (cmds, usedAtEnd, errexit) => {
    for (let s = 0; s < cmds.length;) {
      let e = s; while (cmds[e].op === "|" && e + 1 < cmds.length) e++;
      const last = cmds[e], lead = KEY.exec(cmds[s].text)?.[0] ?? "";
      let c = e + 1; while (c < cmds.length && /^(\}|fi|done|esac)(\s|$)/.test(cmds[c].text) && !/^(&&|\|\|)$/.test(cmds[c].op)) c++;   // the end of the group it is last in
      const grouped = c < cmds.length && /^(\}|fi|done|esac)(\s|$)/.test(cmds[c].text);
      const used = grouped || /\b(if|elif|while|until)\b|!/.test(lead) || last.op === "&&" || last.op === "||" || errexit || (usedAtEnd && e === cmds.length - 1);
      for (let k = s + 1; k <= e; k++) {
        const t = cmds[k].text;
        if (quiet(t)) found.push({ line: cmds[k].line, rule: 1, text: t }); else if (used && early(t)) found.push({ line: cmds[k].line, rule: 2, text: t });
      }
      for (let k = s; k <= e; k++) for (const sub of cmds[k].subs) { const flows = !sub.proc && (sub.group || (s === e && assignOnly(cmds[k].text))); walk(sub, flows && used, flows && !!sub.group && errexit); }
      s = e + 1;
    }
  };
  walk(parse(src), false, strict); return found;
}

// exceptions.txt: <file> | <words of the pipeline> | <why it is harmless>
export function exceptions(text) {
  return text.split("\n").filter((l) => l.trim() && !l.startsWith("#")).map((l) => { const [file, part, why] = l.split(" ;; ").map((x) => x?.trim()); return { file, part, why, used: 0 }; });
}
export function check(files, read, list) {
  const out = [];
  for (const f of files) { const src = read(f), lines = src.split("\n");
    for (const h of find(src)) { const x = list.find((e) => e.file === f && lines[h.line - 1].includes(e.part)); if (x) x.used++; else out.push(`${f}:${h.line}: ${h.text.replace(/\s+/g, " ").slice(0, 110)}`); } }
  for (const e of list) { if (!e.part || !e.why) out.push(`exceptions.txt: ${e.file}: write it as "file ;; words of the line ;; reason"`); else if (!e.used) out.push(`exceptions.txt: ${e.file}: "${e.part}" matches nothing any more, take it out`); }
  return out;
}
export const scripts = () => execFileSync("git", ["ls-files", "*.sh"], { cwd: REPO, encoding: "utf8" }).split("\n").filter((f) => f && existsSync(join(REPO, f)));
export const readRepo = (f) => readFileSync(join(REPO, f), "utf8");
export const repoExceptions = () => exceptions(readFileSync(join(HERE, "exceptions.txt"), "utf8"));

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2), out = args.length ? check(args, (f) => readFileSync(f, "utf8"), []) : check(scripts(), readRepo, repoExceptions());
  for (const l of out) console.log(l);
  console.log(out.length ? `${out.length} to fix: read the output into a variable, then grep -q ... <<< "$out"` : "early exits: none");
  process.exitCode = out.length ? 1 : 0;
}
