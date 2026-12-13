// Overview on the industry spaces language (docs/superpowers/plans/2026-12-01-admin-spaces-overview.md, Task 6): the
// database reads it uses, the panels it keeps and drops, and where an industry space leads.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("Overview reads the three database answers, each with its own loading state", () => {
  const o = src("OwnerOverview.jsx");
  for (const fn of ["zella_admin_industry_summary", "zella_admin_happening_now", "zella_admin_attention"]) {
    assert.match(o, new RegExp(`rpc\\("${fn}"`), fn);
  }
  assert.equal((o.match(/useRefreshable\(/g) ?? []).length, 4, "overview_data plus the three reads");
  assert.match(o, /callOwnerFunction\("overview_data"\)/);
});

test("Overview is built from the shared parts, top to bottom", () => {
  const o = src("OwnerOverview.jsx");
  // rebuilt from the owner's shadcn UI Kit Website Analytics dashboard (D-283): the numbers in stat cards, calls today
  // by industry and the AI share beside it, then Needs you and the lists, each in a kit card
  const order = ["<StatRow", "<CallsTodayCard", "<AiShareCard", "<NeedsChips", ">Your industries<", 'title="Blocked from going live"', 'title="Setups in progress"', 'title="Upcoming cancellations"', "<HappeningNow"];
  const at = order.map((s) => o.indexOf(s));
  at.forEach((i, k) => assert.ok(i > 0, `${order[k]} is on the page`));
  assert.deepEqual([...at].sort((a, b) => a - b), at, "in the planned order");
  assert.match(o, /<IndustrySpaceCard/);
  // the industries with no business yet are one tile, never left out silently
  assert.match(o, /more industries/);
  assert.match(o, /\.others/);
});

test("Overview drops the setup funnel, the recent businesses table and the old activity list", () => {
  const o = src("OwnerOverview.jsx");
  for (const gone of ["Setup pipeline", "Recently added businesses", "Recent activity", "op-funnel"]) assert.ok(!o.includes(gone), gone);
});

test("an industry space opens the Businesses list filtered to that industry, also from the address", () => {
  const dash = src("OwnerDashboard.jsx");
  assert.match(dash, /onOpenIndustry=\{allowed\(navItem\("Businesses"\)\) \? \(id\) => openList\(\{ industryId: id \}\) : null\}/);
  assert.match(dash, /get\("industry"\)/);
  assert.match(src("OwnerOverview.jsx"), /onOpenIndustry=\{onOpenIndustry\}/);
});

test("review fixes: the waiting count comes only from a complete Needs you list, and each panel says when it is out of date", () => {
  const o = src("OwnerOverview.jsx");
  // a failed or loading attention read is never "Nothing is waiting for you" (UX-1, NN-11)
  assert.match(o, /value: needsComplete \? count\(needsYouCount\) : "Not available"/);
  // the last good data after a failed refresh is labeled, in the industries, Happening now and Needs you (UX-1)
  assert.match(o, /function staleNote\(r\)/);
  assert.match(o, /The latest refresh failed/);
  for (const r of ["ind", "now", "att"]) assert.match(o, new RegExp(`staleNote\\(${r}\\)`), r);
  // the card counts answered calls, the same thing the greeting says
  assert.match(src("admin/spaces/IndustrySpaceCard.jsx"), /<dt[^>]*>Answered today<\/dt>/);
});

test("review fixes: saving colors keeps the rest of the industry form as the admin left it (UX-5)", () => {
  const page = src("IndustryConfiguration.jsx");
  assert.doesNotMatch(page, /onSaved=\{\(\) => load\(/);
  assert.match(page, /onSaved=\{\(identity\) => setIndustries\(\(list\) => list\.map\(\(i\) => \(i\.id === selected\.id \? \{ \.\.\.i, identity \} : i\)\)\)\}/);
  assert.match(src("admin/spaces/IdentityEditor.jsx"), /onSaved\?\.\(r\?\.identity \?\? draft\)/);
});

test("review fixes: a missing answer is never an empty list or today's count (UX-1, NN-11)", () => {
  const o = src("OwnerOverview.jsx");
  // Happening now: an answer that isn't a list goes to the failed state, never "Nothing has happened yet"
  assert.match(o, /const loadHappening = async \(\) => \{[\s\S]{0,120}?Array\.isArray\(rows\)\) throw /);
  // Needs you is complete only with both reads current: the attention list and the overview's blocked count
  assert.match(o, /const needsComplete = att\.status === "ok" && r\.status === "ok" && blocked !== null;/);
  assert.match(o, /blocked === null \? "Only part of this list could be loaded: businesses blocked from going live couldn't be counted\."/);
  // today's calls come only from a current industry read, never yesterday's kept after a failed refresh
  assert.match(o, /<CallsTodayCard data=\{ind\.status === "ok" \? callsByIndustry\(industries, 6\) : null\}/);
});

test("review fixes: unsaved colors are guarded like the rest of the industry form (UX-5)", () => {
  const page = src("IndustryConfiguration.jsx");
  const editor = src("admin/spaces/IdentityEditor.jsx");
  assert.match(editor, /onDirtyChange\?\.\(changed\)/);
  assert.match(page, /<IdentityEditor [^>]*onDirtyChange=\{setIdentityDirty\}/);
  assert.match(page, /const unsaved = dirty \|\| identityDirty;/);
  // switching industry and Try again ask first when only the colors changed
  // (the same industry returns early, closing New industry if it is open: review 6176877194)
  assert.match(page, /function select\(id\) \{[^{}]*if \(id === selectedId\) \{\n\s+if \(creating\) \{[^{}]*\}\n\s+return;\n\s+\}\n\s+if \(unsaved\) \{/);
  assert.match(page, /function retry\(\) \{\s*if \(unsaved\) \{/);
  assert.match(page, /\{pendingReload && unsaved && \(/);
  // Discard and reload throws the colors draft away too (a fresh editor)
  assert.match(page, /key=\{`identity-\$\{selected\.id\}-\$\{identityReset\}`\}/);
});

// Owner decision (4 Dec 2026): the Overview's Setups in progress list names the same next step as the Setups page, from
// the same read (zella_admin_setup_resume) and the same words (nextStepNote, savedResume)
test("Overview: each setup in progress names the step the wizard opens, as the Setups page does", async () => {
  const { resumeFor, nextStepNote } = await import("../src/businessList.js");
  const answer = { id: "a", status: "communications_setup", savedSteps: { business: "t", owner: "t", integrations: "t", receptionist: "t" }, savedFrom: "started", liveSyncPending: {}, planSaved: false };
  const read = { key: "a,b", byId: { a: answer }, failed: false };
  assert.equal(resumeFor(read, "a,b", "a"), answer);
  assert.equal(resumeFor(read, "a,b", "b"), "failed", "answered without this draft: not available, never guessed");
  assert.equal(resumeFor(read, "a,b,c", "a"), "loading", "an answer for another list is not this one's");
  assert.equal(resumeFor({ key: "a,b", byId: {}, failed: true }, "a,b", "a"), "failed");
  assert.equal(resumeFor(null, "a", "a"), "loading");
  assert.equal(nextStepNote("communications_setup", resumeFor(read, "a,b", "a")), "Next: Hours and services");
  const page = src("OwnerOverview.jsx");
  assert.match(page, /rpc\("zella_admin_setup_resume", \{ p_ids: ids \}\)/);
  assert.match(page, /<span className="op-next">\{nextStepNote\(b\.status, resumeFor\(resume, idsKey, b\.id\)\)\}<\/span>/);
  // one next step only: the stage word for a draft is "Draft", never the status ladder's own "next step" beside it
  assert.match(page, /<span>\{b\.industry\}, \{setupDone\(b\.status\) \? stageLabel\(b\.status\) : "Draft"\}, updated \{timeAgo\(b\.updatedAt\)\}<\/span>/);
});

test("Overview in the shadcn UI Kit layout keeps every read and honest state", () => {
  const o = src("OwnerOverview.jsx");
  // the panels are kit cards; the five numbers are stat cards, each still a link only when allowed
  assert.match(o, /from "@\/components\/ui\/card"/);
  assert.equal((o.match(/<StatCard /g) ?? []).length, 5, "the five numbers");
  assert.match(src("admin/overview/StatCard.jsx"), /data-section="stats"/);
  // the AI share is drawn only from the two server counts, and says so in words when either is unknown
  assert.match(o, /<AiShareCard calls=\{s\?\.callsLast30Days\} aiCalls=\{s\?\.aiCallsLast30Days\}/);
  assert.match(src("admin/overview/AiShareCard.jsx"), /"Not available"/);
});

// CodeAnt on pull request 802: the chart cards' titles are headings, so screen reader users can jump to them.
test("the Overview's chart cards are headed", () => {
  assert.match(src("admin/overview/AiShareCard.jsx"), /<h2 [^>]*>AI receptionists<\/h2>/);
  assert.match(src("admin/overview/CallsTodayCard.jsx"), /<h2 [^>]*>Calls today by industry<\/h2>/);
});

// CodeAnt on pull request 802: "All businesses" opens the whole list, clearing any earlier search or filter, the same
// way the Live businesses number does (OwnerDashboard openList(null)).
test("All businesses opens the unfiltered list", () => {
  const o = src("OwnerOverview.jsx");
  assert.match(o, /onClick=\{links\.businesses\?\.onClick \?\? \(\(\) => onNavigate\("Businesses"\)\)\}>All businesses</);
  assert.match(src("admin/overview/AiShareCard.jsx"), /aria-label=\{pct === null \? \(known \? "No calls yet, so no share handled by AI receptionists" : /);
});

test("CodeAnt on #802: the Canceling number is the full count, not the eight names the panel lists", () => {
  const ov = src("OwnerOverview.jsx");
  assert.match(ov, /label: "Canceling", value: show\(s\?\.cancelling\)/);
  assert.doesNotMatch(ov, /count\(list\("upcomingCancellations"\)\.length\)/);
});

test("CodeAnt on #802: the space under the Overview heading comes from the page gap alone", () => {
  // the page stacks its parts with a 16px gap; the shared heading also has a 26px bottom margin, so on Overview the two
  // added up to 42px under the heading and 16px everywhere else
  assert.match(src("OwnerOverview.jsx"), /<section className="owner-page sp-overview [^"]*tw:gap-4/);
  const css = src("admin/spaces/spaces.css");
  assert.match(css, /\.sp-overview\s*>\s*\.owner-page-heading\s*\{\s*margin-bottom:\s*0;?\s*\}/);
});

test("CodeAnt on #802: the industry grid and the Needs you chips add no space of their own on Overview", () => {
  // the industry grid (24px) ends its section and the Needs you chips (20px) sit inside a padded card, so their bottom
  // margins stacked on the page gap and the card padding; other pages keep them
  const css = src("admin/spaces/spaces.css");
  assert.match(css, /\.sp-overview \.sp-spaces-grid,\s*\.sp-overview \.sp-needs\s*\{\s*margin-bottom:\s*0;?\s*\}/);
  assert.match(css, /\.sp-spaces-grid \{[^}]*margin-bottom: 24px/, "other pages keep the grid's margin");
});

test("owner, 13 Dec 2026: Refresh stays off until the Locations read finishes", () => {
  // usePilotLocations says when its read is running; the newest read clears it, an older or unmounted one never does
  const api = src("business/locationsApi.js");
  const hook = api.slice(api.indexOf("export function usePilotLocations"));
  assert.match(hook, /const \[loading, setLoading\] = useState\(true\)/);
  assert.match(hook, /setLoading\(true\);/);
  assert.match(hook, /finally \{ if \(current\(\)\) setLoading\(false\); \}/);
  assert.match(hook, /return \{[^}]*\bloading\b[^}]*reload \}/);
  assert.match(src("OwnerOverview.jsx"), /const anyLoading = [^;]*pilotLocs\.loading/);
});

test("owner, 13 Dec 2026: Overview's empty state Create button is outline, so the header keeps the one primary (UX-7)", () => {
  const b = src("OwnerOverview.jsx").match(/<Button[^>]*>\s*<Icon name="add" size="sm" \/>\s*Create your first business/);
  assert.ok(b, "the empty state's Create button");
  assert.match(b[0], /variant="outline"/);
});

test("the Overview shows the five number cards DESIGN_SYSTEM.md names", () => {
  assert.equal((src("OwnerOverview.jsx").match(/<StatCard label=/g) ?? []).length, 5);
});

test("an industry summary that isn't an answer is a failed read, never a crash (UX-1)", () => {
  // a null or shapeless answer reached `industries.length` and took the whole Overview down (found by the browser run)
  const o = src("OwnerOverview.jsx");
  const fn = o.slice(o.indexOf("const loadIndustries"), o.indexOf("const loadHappening"));
  assert.match(fn, /Array\.isArray\(\w+\?\.industries\)/);
  assert.match(fn, /throw new Error\("Industry spaces could not be read\."\)/);
});

test("CodeAnt on #802: a number card shows a change only when the server sends something to compare with (UX-1)", () => {
  const doc = readFileSync(new URL("../../docs/DESIGN_SYSTEM.md", import.meta.url), "utf8");
  const row = doc.split("\n").find((l) => l.startsWith("| Number card |")) ?? "";
  assert.match(row, /only when the server sends a figure to compare with/);
  // the Overview's answer has no earlier period, so its cards show none
  assert.doesNotMatch(src("admin/overview/StatCard.jsx"), /change|delta|trend/i);
});

test("an industry card's business rows are off when nothing opens them (the identity editor's preview)", () => {
  const card = readFileSync(new URL("../src/admin/spaces/IndustrySpaceCard.jsx", import.meta.url), "utf8");
  assert.match(card, /<button type="button" onClick=\{\(\) => onOpenBusiness\?\.\(b\.id\)\} disabled=\{!onOpenBusiness\}/);
});

test("owner, 13 Dec 2026 (CodeAnt on #812): with the Locations pilot switched off, no locations show, the pilot's included", () => {
  // zella_location_pilot_state keeps the named business while switch_on is false; off means off
  const hook = src("business/locationsApi.js").slice(src("business/locationsApi.js").indexOf("export function usePilotLocations"));
  assert.match(hook, /if \(!p\?\.business_id \|\| p\.switch_on === false\) \{ if \(current\(\)\) setS\(null\); return; \}/);
});

test("CodeAnt on #812: Refresh reads the setups' next steps again, even when the same setups are in progress", () => {
  // the read follows each overview answer (a new object after every reload), not only a change in which setups
  assert.match(src("OwnerOverview.jsx"), /rpc\("zella_admin_setup_resume", \{ p_ids: ids \}\)[\s\S]*?\}, \[idsKey, data\]\);/);
});

test("CodeAnt on #812: a 0% share draws no arc (a round cap would paint a dot)", () => {
  assert.match(src("admin/overview/AiShareCard.jsx"), /\{pct > 0 \? <circle cx="60" cy="60" r=\{r\}/);
});
