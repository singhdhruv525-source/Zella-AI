#!/usr/bin/env node
// Zella Voice date rule (date and time zone review of 2 Dec 2026, F14; owner decisions AA23, AA27; ARC-7): a moment is
// turned into words only with the zone it is shown in. Outside web/src/lib/time.js this refuses:
//   1. toLocaleDateString(...) and toLocaleTimeString(...) without a timeZone in the call;
//   2. toLocaleString(...) with date or time options (month, day, hour, ...) and no timeZone;
//   3. Intl.DateTimeFormat(...) without a timeZone;
//   4. the device's own clock: getHours, setHours, getDate, setDate, getDay, getMonth, getFullYear, getMinutes,
//      setMinutes, getTimezoneOffset (use lib/time.js zoneDay, zoneMidnight, addDays instead);
//   5. today as the UTC date (new Date().toISOString().slice(0, 10)): after 19:00 EST that is tomorrow (F12, F20).
// A line may opt out only with the comment "device zone, labelled" when the screen says in words that it shows the
// device's zone (for example a picker labelled "Your local date and time").
// Usage: node scripts/check-dates.mjs [--root <dir>]   (exit 1 when anything is found)
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const rootArg = process.argv.indexOf("--root");
const ROOT = rootArg > 0 ? process.argv[rootArg + 1] : fileURLToPath(new URL("../src", import.meta.url));   // a decoded path (a checkout path with a space)
const ALLOWED = new Set(["lib/time.js"]);
const DATE_OPTS = /\b(month|day|hour|minute|year|weekday|dateStyle|timeStyle|second)\b/;
const DEVICE = /\.(get|set)(Hours|Date|Day|Month|FullYear|Minutes)\s*\(|\.getTimezoneOffset\s*\(/g;

function files(dir) {
  return readdirSync(dir).flatMap((n) => {
    const p = join(dir, n);
    if (statSync(p).isDirectory()) return files(p);
    return /\.(jsx?|tsx?|mjs)$/.test(n) && !/\.test\.|_test\./.test(n) ? [p] : [];
  });
}

const stripComments = (src) => src.replace(/\/\*[\s\S]*?\*\//g, (m) => (m.includes("device zone, labelled") ? m : m.replace(/[^\n]/g, " ")))
  .replace(/(^|[^:"'`\\])\/\/[^\n]*/g, (m, p) => (m.includes("device zone, labelled") ? m : p));

// the text of a call's arguments, from the "(" at i to its matching ")"
function args(src, i) {
  let depth = 0;
  for (let j = i; j < src.length; j++) {
    if (src[j] === "(") depth++;
    else if (src[j] === ")" && --depth === 0) return src.slice(i + 1, j);
  }
  return src.slice(i + 1);
}

export function check(src) {
  const text = stripComments(src);
  const found = [];
  const line = (i) => text.slice(0, i).split("\n").length;
  const optedOut = (i) => text.split("\n")[line(i) - 1].includes("device zone, labelled");
  for (const m of text.matchAll(/\b(toLocaleDateString|toLocaleTimeString|toLocaleString)\s*\(|\bIntl\.DateTimeFormat\s*\(/g)) {
    const a = args(text, m.index + m[0].length - 1);
    const name = m[1] ?? "Intl.DateTimeFormat";
    if (/timeZone\b/.test(a) || optedOut(m.index)) continue;
    if (name === "toLocaleString" && !DATE_OPTS.test(a)) continue;   // numbers: "1,203", "$12.00"
    found.push({ line: line(m.index), what: `${name} without a timeZone` });
  }
  for (const m of text.matchAll(/new Date\(\)\.toISOString\(\)\.slice\(0, ?10\)/g)) {
    if (!optedOut(m.index)) found.push({ line: line(m.index), what: "today as the UTC date" });
  }
  for (const m of text.matchAll(DEVICE)) {
    if (!optedOut(m.index)) found.push({ line: line(m.index), what: `the device's clock (${m[0].slice(1).replace(/\s*\($/, "")})` });
  }
  return found;
}

// run directly: compare URLs both ways encoded, or a path with a space would skip every check and still pass
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  let n = 0;
  for (const f of files(ROOT)) {
    const rel = relative(ROOT, f);
    if (ALLOWED.has(rel)) continue;
    for (const x of check(readFileSync(f, "utf8"))) { console.log(`${rel}:${x.line}: ${x.what} (web/src/lib/time.js formats with an explicit zone)`); n++; }
  }
  if (n) { console.log(`\n${n} date${n === 1 ? "" : "s"} shown without a time zone.`); process.exit(1); }
}
