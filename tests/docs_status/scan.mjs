// Finds the places where a document says a migration is not applied, and which files each one is about. Used by
// applied_test.mjs. Text only: no database, no network.

// "not applied" and its forms. "wasn't applied when", "not applied: ..." about a moment in the past is history (PAST).
const CLAIM = /\b(?:not\s+(?:yet\s+)?applied|not\s+been\s+applied|isn[’']t\s+(?:yet\s+)?applied|aren[’']t\s+(?:yet\s+)?applied|unapplied)\b/gi;
const PAST = /\b(?:was|were|had|did|then|if|when|unless) (?:still )?$/i;
const THEN = /^\s+(?:then|at the time|on that day|when (?:this|it) was written)\b/i;
const NAME = /zella_[a-z0-9_]+/g;

// sql/MANIFEST: migration name -> the day it reached production, in words, or "by 30 Nov 2026" for the first ones, whose
// lines carry no date (the file's own heading says what production had on that day)
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
export function appliedDates(manifest) {
  const out = new Map();
  for (const line of manifest.split("\n")) {
    const m = line.match(/^(zella_\w+)\s*(?:#\s*(.*))?$/);
    if (!m) continue;
    const note = m[2] ?? "";
    const day = note.match(/^(\d{1,2} [A-Z][a-z]{2} 20\d\d)/), held = note.match(/^held set (\d{1,2} [A-Z][a-z]{2})\b/), log = note.match(/^log (20\d\d)(\d\d)(\d\d)\d{6}/);
    out.set(m[1], day ? day[1] : held ? `${held[1]} 2026` : /^max \d+/.test(note) ? "9 Dec 2026" : log ? `${+log[3]} ${MONTHS[+log[2] - 1]} ${log[1]}` : "by 30 Nov 2026");
  }
  return out;
}

// blocks: a table row, a list item or a paragraph, each on its own, with where it starts
export function blocks(text) {
  const out = []; let at = 0, cur = null, fence = false;
  for (const line of text.split("\n")) {
    if (/^\s*```/.test(line)) { fence = !fence; cur = null; }
    else if (fence || !line.trim()) cur = null;
    else if (!cur || /^\s*(\||#|[-*] |\d+\. |>)/.test(line) || cur.row) { cur = { start: at, end: at + line.length, row: /^\s*\|/.test(line) }; out.push(cur); }
    else cur.end = at + line.length;
    at += line.length + 1;
  }
  return out.map((b) => ({ start: b.start, row: b.row, text: text.slice(b.start, b.end) }));
}

// the migrations a piece of text names (known: every one there is, so a function's or a table's name isn't taken for a
// file). Where it writes some as files ("x.sql"), only those count: the other names are what the file makes
let known = null;
const names = (s) => {
  const all = [...s.matchAll(NAME)].map((m) => ({ n: m[0].replace(/_rollback$/, ""), file: s.startsWith(".sql", m.index + m[0].length) })).filter((x) => !known || known.has(x.n));
  const files = all.filter((x) => x.file);
  return [...new Set((files.length ? files : all).map((x) => x.n))];
};
// the round bracket a position is in, or null
function bracket(s, i) {
  let d = 0, a = i - 1;
  for (; a >= 0; a--) { if (s[a] === ")") d++; else if (s[a] === "(" && d-- === 0) break; }
  if (a < 0) return null;
  let b = i; d = 0;
  for (; b < s.length; b++) { if (s[b] === "(") d++; else if (s[b] === ")" && d-- === 0) break; }
  return [a, b];
}
// the sentence (or table cell) around a position: ends at ". ", "; " outside brackets, or "|"
function sentence(s, i) {
  const stop = /(?:[.!?](?:\*\*)?\s|\|)/g; let a = 0, b = s.length, m;
  while ((m = stop.exec(s))) { if (m.index < i) a = m.index + m[0].length; else { b = m.index; break; } }
  return [a, b];
}

// the migrations one "not applied" is about: those named in the same brackets; else in the brackets right after it; else
// the ones named just before it in its sentence; else just after it; for a status cell (a short one, such as "Decided
// (built, not applied)"), else the row's last cell that names any. A claim that names nothing is never guessed at
export function about(block, i, len) {
  const s = block.text, after = i + len;
  const near = (from, to) => names(s.slice(from, to));
  const br = bracket(s, i);
  // a status table: the row's first cell is the file the row is about, and "needs x.sql" further on is another one
  const own = block.row && !br ? s.match(/^\s*\|\s*`(?:sql\/)?(zella_\w+)\.sql`\s*\|/) : null;
  if (own && (!known || known.has(own[1]))) return [own[1]];
  if (br) {
    const semiA = Math.max(br[0], s.lastIndexOf(";", i)), semiB = s.indexOf(";", after);
    const before = near(semiA, i); if (before.length) return before;
    const next = near(after, semiB > 0 && semiB < br[1] ? semiB : br[1]); if (next.length) return next;
    const all = near(br[0], br[1]); if (all.length) return all;
  } else {
    const open = s.slice(after).match(/^[^().;|]{0,30}\(/);
    if (open) { const o = after + open[0].length - 1, c = bracket(s, o + 1); const n = c ? near(o, c[1]) : []; if (n.length) return n; }
  }
  const [a, b] = sentence(s, i), from = br ? br[0] : i;
  const before = near(a, from); if (before.length) return br ? before.slice(-1) : before;
  const next = near(br ? br[1] : after, b); if (next.length) return next.slice(0, br ? 1 : undefined);
  if (block.row && s.lastIndexOf("|", i) >= 0 && (s.indexOf("|", after) + 1 || s.length) - s.lastIndexOf("|", i) <= 80) for (const cell of s.split("|").reverse()) { const n = names(cell); if (n.length) return n; }
  return [];
}

// every "not applied" in a text: { index, length, line, words, names }
export function claims(text, migrations = null) {
  const out = []; known = migrations && new Set(migrations);
  for (const block of blocks(text)) for (const m of block.text.matchAll(CLAIM)) {
    if (PAST.test(block.text.slice(0, m.index).replace(/\s+/g, " ")) || THEN.test(block.text.slice(m.index + m[0].length))) continue;
    const index = block.start + m.index;
    out.push({ index, length: m[0].length, line: text.slice(0, index).split("\n").length, words: m[0].replace(/\s+/g, " "), names: about(block, m.index, m[0].length) });
  }
  return out;
}

// the claims that are wrong: about a file sql/MANIFEST lists as applied
export function wrong(text, applied, migrations = null) {
  return claims(text, migrations).map((c) => ({ ...c, applied: c.names.filter((n) => applied.has(n)) })).filter((c) => c.applied.length);
}
