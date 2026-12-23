// CRM Today (owner, 13 Dec 2026, page by page fix): number cards say nothing when both weeks are empty, a failed load
// reads "Couldn't load" (never "Not available", UX-1), and every card's empty state is the shared one, with the loader
// while it waits and the New booking button on an empty day.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const src = readFileSync(new URL(process.env.TODAY_SRC ?? "../src/BusinessToday.jsx", import.meta.url), "utf8");
const start = src.indexOf("function trend(");
const end = src.indexOf("\n}\n", start) + 3;
const ctx = vm.createContext({});
vm.runInContext(`${src.slice(start, end)}; this.trend = trend;`, ctx);

test("no change line when both weeks have none; real changes still read in words", () => {
  assert.equal(ctx.trend(0, 0), null);
  assert.equal(ctx.trend(4, 4).text, "Same as last week");
  assert.equal(ctx.trend(3, 0).text, "New vs last week");
  assert.equal(ctx.trend(6, 4).text, "Up 50% vs last week");
});

test("a card that failed to load says so; nothing reads Not available", () => {
  assert.doesNotMatch(src, /Not available/);
  assert.match(src, /Couldn't load/);
});

test("Today's empty cards use the shared empty state and loader", () => {
  assert.match(src, /import \{ EmptyState \} from "\.\/ui\/EmptyState"/);
  assert.match(src, /if \(title === LOADING\) return <ZellaLoader \/>/);
  assert.doesNotMatch(src, /className="ba-empty"/);
  assert.match(src, /action=\{!loading && data && tab === "all" && canEdit[\s\S]{0,200}onBook\(\{ date: day \}\)/);
});

test("on phones the odd last number card spans the row, inside the one narrow-screen block", () => {
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  const i = css.indexOf("  .td-kpis { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; }");
  assert.ok(i > 0);
  assert.match(css.slice(i, i + 300), /\.td-kpis > :last-child:nth-child\(odd\) \{ grid-column: 1 \/ -1; \}/);
  assert.equal((css.match(/\.td-kpis \{ grid-template-columns: repeat\(2/g) ?? []).length, 1);
});

test("spam protection that isn't set up reads Not set up yet, not a failed load", () => {
  assert.match(src, /current\.missing \? "Not set up yet" : "Couldn't load"/);
  // once on the spam card, once on the Open work number (when its function isn't deployed)
  assert.equal((src.match(/Not set up yet/g) ?? []).length, 2, "the spam card and Open work say it once each");
});

test("a failed load never reads as an empty day, empty activity or empty work", () => {
  assert.match(src, /!data \? `Couldn't load \$\{bookingWord\.toLowerCase\(\)\}`/);
  assert.match(src, /!data \? "Couldn't load activity" : "No activity yet"/);
  assert.match(src, /failed \? "Couldn't load open work" : work === null \? "Open work isn't available yet"/);
  assert.match(src, /const workFailed = !!ops\.error && !workMissing;/);
  // a table id that no longer exists reads the plain word "Table" (no claim about why it is missing)
  assert.match(src, /a\.table_ids\.map\(\(id\) => tableNames\[id\] \?\? "Table"\)/);
});

test("New booking from Today books on the day being looked at; a missing spam table is not a failed load", () => {
  assert.doesNotMatch(src, /onClick=\{\(\) => onBook\(\)\}/);
  assert.match(src, /onBook\(\{ date: day \}\)/);
  assert.match(src, /a\.error\.code === "42P01"/);
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
  assert.match(app, /else if \(opts\?\.date\) setBookInitial\(\{ date: opts\.date \}\);/);
});

test("when Today's main read fails, every card built from it says Couldn't load instead of looking empty", () => {
  assert.match(src, /<TodayFailed\.Provider value=\{!loading && !data\}>/);
  assert.match(src, /if \(failed\) return <EmptyState compact alert icon="error" title="Couldn't load this card">/);
});

test("the Open work number says Couldn't load when its read failed, matching its card", () => {
  assert.match(src, /label="Open work"[^\n]*unavailable=\{\(!data && !loading\) \|\| \(data != null && data\.work === null\)\}/);
});

test("the phone's sticky New booking books on the day Today shows", () => {
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
  assert.match(app, /openBooking\(current\.key === "today" && todayDay \? \{ date: todayDay \} : undefined\)/);
  assert.match(app, /onDayChange=\{setTodayDay\}/);
  assert.match(src, /useEffect\(\(\) => \{ onDayChange\?\.\(day\); \}, \[day, onDayChange\]\);/);
});

test("cards without an icon tile use the full width (Spam protection page)", () => {
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  assert.match(css, /\.td-kpi > \.td-kpi-body:first-child\s*\{[^}]*grid-column:\s*1\s*\/\s*-1/);
});

test("the Spam card tells screen readers when it failed or is not set up", () => {
  const src = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  assert.match(src, /Spam: couldn't load/);
  assert.match(src, /Spam: not set up yet/);
});

test("choosing another day clears the old day's data first", () => {
  const src = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  // the data carries its own day, so the very first render for a new day already shows no old rows (no effect wait)
  assert.match(src, /const data = loaded\?\.day === day \? loaded : null;/);
  assert.match(src, /setData\(\{\n\s+day,\n\s+workFailed,/);
});

test("between choosing a day and its load starting, cards wait instead of saying Couldn't load", () => {
  const src = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  assert.match(src, /const \[loadingState, setLoading\] = useState\(true\);/);
  assert.match(src, /const loading = loadingState \|\| \(data === null && failure\?\.day !== day\);/);
});

test("the table layout card loads on its own, so the main read's failure never covers it", () => {
  const src = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  assert.match(src, /<TodayFailed\.Provider value=\{false\}><TableLayoutCard /);
});

test("the design notes no longer say number cards have no coloured tile", () => {
  const doc = readFileSync(new URL("../../docs/DESIGN_SYSTEM.md", import.meta.url), "utf8");
  assert.doesNotMatch(doc, /never a coloured tile \(Calendar/);
  assert.doesNotMatch(doc, /text colour, no coloured tile\./);
});

test("Open work never shows 0 when its count isn't available, and says Not set up yet when it isn't deployed", () => {
  const src = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  assert.match(src, /function Kpi\(\{ icon, label, value, change, loading, unavailable, unavailableText = "Couldn't load" \}\)/);
  assert.match(src, /unavailable=\{\(!data && !loading\) \|\| \(data != null && data\.work === null\)\} unavailableText=\{data\?\.workMissing \? "Not set up yet" : "Couldn't load"\}/);
  assert.match(src, /setData\(\{\n\s+day,\n\s+workFailed,\n\s+workMissing,/);
});

test("a failed refresh says the figures shown are the last ones loaded", () => {
  const src = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  assert.match(src, /Couldn't load everything: \{error\}\{data \? " Showing the last figures loaded\." : ""\}/);
});

test("loadingState is declared before loading reads it (a read before would crash Today)", () => {
  const src = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  assert.ok(src.indexOf("const [loadingState, setLoading] = useState(true);") < src.indexOf("const loading = loadingState ||"));
});

test("a new day whose load failed stops waiting and shows the failure; an older day's failure never shows on a new day", () => {
  const src = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  // the failure names its day, like the data: choosing another day after a failure waits for that day's load
  assert.match(src, /const \[failure, setFailure\] = useState\(null\);/);
  assert.match(src, /const error = failure\?\.day === day \? failure\.text : "";/);
  assert.match(src, /setFailure\(\{ day, text: friendly\(err\) \}\)/);
  assert.ok(src.indexOf("const [failure, setFailure] = useState(null);") < src.indexOf("const loading = loadingState ||"), "failure is declared before loading reads it");
});

test("Refresh and Try again read the table board again even when the main read failed", () => {
  const src = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  // keyed on the page's refresh round, not on the main read's data (which stays the same when that read fails)
  assert.match(src, /<TableLayoutCard workspace=\{workspace\} tz=\{tz\} refresh=\{`\$\{refresh\}:\$\{tableRound\}`\} onGo=\{onGo\} \/>/);
});

test("Spam card: a new day, refresh or business shows the loader, never the previous query's count as current", () => {
  const today = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  assert.match(today, /if \(!allowed\) return undefined;\n    let live = true;\n    setState\(\{ key: queryKey, loading: true \}\);/);
});

test("a failed card names the page's own retry button", () => {
  const today = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  assert.match(today, /title="Couldn't load this card">Nothing was changed\. Use Try again at the top of the page\.<\/EmptyState>/);
  assert.match(today, />Try again<\/button><\/div>\}/);
});

test("Tasks: while the last tasks wait for Undo, the card says they were marked done, not that nothing is left", () => {
  const today = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  // hidden tasks whose change is still waiting (store.has) can be undone; a sent one waits only for the list to refresh
  assert.match(today, /const hiddenTasks = \(data\?\.tasks \?\? \[\]\)\.filter\(\(t\) => views\.get\(t\.id\)\?\.hidden\);/);
  assert.match(today, /const tasksWaitingUndo = hiddenTasks\.some\(\(t\) => store\.has\(t\.id\)\);/);
  assert.match(today, /hiddenTasks\.length \? "Marked done" : "Nothing to follow up"/);
  assert.match(today, /tasksWaitingUndo \? "Saving\. While the message below still shows Undo, you can bring a task back\." : hiddenTasks\.length \? "Saved\. The list updates when Today reads again\." : "Tasks from calls, leads and your team appear here\."/);
});

test("Table layout: a refresh shows the floor plan as updating (aria-busy, dimmed), never stale seating as current", () => {
  const today = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  assert.match(today, /setState\(\(s\) => \(\{ \.\.\.s, loading: true \}\)\);/);
  assert.match(today, /<div className=\{state\.loading \? "td-layout-busy" : undefined\} aria-busy=\{state\.loading \|\| undefined\}>/);
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  assert.match(css, /\.td-layout-busy \{ opacity: 0\.6; \}/);
});

test("the Spam card shows a count only for the day, business and refresh it was read for, from the very first draw", () => {
  const src = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  assert.match(src, /const queryKey = `\$\{workspace\.id\}\|\$\{day\}\|\$\{tz\}\|\$\{refresh\}`;/);
  assert.match(src, /const current = state\.key === queryKey \? state : \{ loading: true \};/);
  assert.match(src, /setState\(\{ key: queryKey, loading: false, data: a\.data, prev: b\.error \? null : b\.data \}\);/);
});

test("Table layout shows the loader, not the old error, while it tries again after a failed load", () => {
  const today = readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8");
  assert.match(today, /\{state\.error && !state\.loading \? <Empty icon="error" title="Couldn't load the tables">\{state\.error\}<\/Empty>\n\s+: !state\.data \|\| \(state\.error && state\.loading\) \? <Empty title=\{LOADING\} \/>/);
});

test("the refresh failure banner is announced to screen readers (role alert)", () => {
  assert.match(src, /\{error && <div className="ba-banner error" role="alert">Couldn't load everything:/);
});

test("the Marked done hint never points at an Undo message that may already be gone", () => {
  assert.match(src, /tasksWaitingUndo \? "Saving\. While the message below still shows Undo, you can bring a task back\."/);
  assert.doesNotMatch(src, /"Use Undo in the message below to bring a task back\."/);
});
