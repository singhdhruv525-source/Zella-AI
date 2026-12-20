// The viewer's and the screen's time zones while they load and change (PR #191 review of 3 Dec 2026; owner decision
// AA23; UX-1): a slow profile answer never replaces a zone saved since, a save is reported only when the answer says
// what was saved, screens that turn days into instants reload when the zone changes, and an editor keeps the zone its
// fields were filled in. No DOM or database: lib/time.js directly, and the screens' source where the wiring is the fix.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  applyProfileZone, msUntilZoneMidnight, savedZoneFrom, setViewerZone, viewerRevision, viewerZone, viewerZoneIsChosen,
} from "../src/lib/time.js";

const src = (path) => readFileSync(new URL(`../src/${path}`, import.meta.url), "utf8");

test("a profile answer that started before a newer zone was saved does not replace it", () => {
  setViewerZone(null);
  const asked = viewerRevision();                // the profile request starts (it will read New York)
  setViewerZone("America/Los_Angeles");          // meanwhile the person saves Los Angeles
  assert.equal(applyProfileZone(asked, "America/New_York"), false);
  assert.equal(viewerZone(), "America/Los_Angeles");
  const fresh = viewerRevision();                // a request started after the save is applied
  assert.equal(applyProfileZone(fresh, "America/Chicago"), true);
  assert.equal(viewerZone(), "America/Chicago");
  setViewerZone(null);
});

test("every set counts as a change, even to the same zone, so an older answer can't undo it", () => {
  setViewerZone("America/Denver");
  const asked = viewerRevision();
  setViewerZone("America/Denver");
  assert.equal(applyProfileZone(asked, "America/New_York"), false);
  assert.equal(viewerZone(), "America/Denver");
  setViewerZone(null);
});

test("both places that load the profile apply it through the revision check; the admin starts on the device zone", () => {
  for (const file of ["BusinessApp.jsx", "OwnerDashboard.jsx"]) {
    const s = src(file);
    assert.match(s, /const asked = viewerRevision\(\);[\s\S]{0,200}supabase\.rpc\("zella_my_profile"\)/, file);
    assert.match(s, /applyProfileZone\(asked, data\.display_timezone\)/, file);
    assert.doesNotMatch(s, /setViewerZone\(data\.display_timezone\)/, file);
  }
  // the previous account's zone is dropped before the next account's profile is asked for
  assert.match(src("OwnerDashboard.jsx"), /setScreenZone\(null\);\s*setViewerZone\(null\);\s*const asked = viewerRevision\(\);/);
});

test("a save is reported only when the answer says what was saved", () => {
  assert.deepEqual(savedZoneFrom({ display_timezone: "America/Chicago" }), { ok: true, zone: "America/Chicago" });
  assert.deepEqual(savedZoneFrom({ display_timezone: null }), { ok: true, zone: "" });   // follow this device
  for (const bad of [null, undefined, {}, { display_timezone: 7 }, "America/Chicago", []]) assert.equal(savedZoneFrom(bad).ok, false, JSON.stringify(bad));
  setViewerZone("America/Denver");
  const s = src("settings/PersonalPanels.jsx");
  assert.match(s, /const result = savedZoneFrom\(data\);\s*if \(!result\.ok\) \{/);
  assert.doesNotMatch(s, /data\?\.display_timezone \?\? ""/);
  assert.equal(viewerZoneIsChosen(), true);
  setViewerZone(null);
});

test("the Audit logs and Calling usage requests are rebuilt when the zone changes", () => {
  assert.match(src("AuditLogs.jsx"), /\}, \[filters, key\]\);/);
  assert.match(src("settings/CallingUsagePanels.jsx"), /\[biz, r\.from, r\.to, page, zone\]\);/);
});

test("the time until a zone's next midnight, exact across daylight saving", () => {
  // 23:30 EDT on 6 Nov 2027 (03:30Z on the 7th): midnight is 30 minutes away
  assert.equal(msUntilZoneMidnight("America/New_York", new Date("2027-11-07T03:30:00Z")), 30 * 60000);
  // 00:30 EDT on 7 Nov 2027: that day has 25 hours, so the next midnight is 24.5 hours away
  assert.equal(msUntilZoneMidnight("America/New_York", new Date("2027-11-07T04:30:00Z")), 24.5 * 3600000);
  // 23:00 PST on 13 Mar 2027 in Los Angeles: one hour
  assert.equal(msUntilZoneMidnight("America/Los_Angeles", new Date("2027-03-14T07:00:00Z")), 3600000);
});

test("Spam & abuse recalculates its start at the business's midnight", () => {
  const s = src("SpamPage.jsx");
  assert.match(s, /const today = useZoneDay\(workspace\.timezone\);/);
  assert.match(s, /useMemo\(\(\) => daysBackStart\(range, workspace\.timezone, zoneMidnight\(today, workspace\.timezone\)\), \[range, workspace\.timezone, today\]\)/);
  const hook = readFileSync(new URL("../src/lib/useZoneDay.js", import.meta.url), "utf8");
  assert.match(hook, /msUntilZoneMidnight\(zone\)/);
  assert.match(hook, /clearTimeout/);
});

test("date editors keep the zone their fields were filled in: the hint names it and the save reads it", () => {
  // Settings in the UI Kit (owner, 20 Dec 2026): maintenance in kit/PlatformSection.jsx, legal in kit/LegalSection.jsx
  const s = src("settings/kit/PlatformSection.jsx") + src("settings/kit/LegalSection.jsx");
  assert.doesNotMatch(s, /const (localInput|fromLocal|fromLocalKeeping) = \([^)]*\) => [^;]*viewerZone\(\)/, "no helper reads the zone at save time");
  assert.match(s, /const zone = viewerZone\(\);\s*return \{ zone, message: initial\.message \?\? "", starts: localInput\(initial\.starts_at, zone\), ends: localInput\(initial\.ends_at, zone\) \};/);
  // a field nobody changed saves the stored instant (a repeated-hour time never moves on an unrelated save)
  assert.match(s, /startsAt: fromLocalKeeping\(draft\.starts, draft\.zone, initial\.starts_at\)/);
  assert.match(s, /endsAt: fromLocalKeeping\(draft\.ends, draft\.zone, initial\.ends_at\)/);
  assert.match(s, /yourClock\(draft\.zone\)/);
  assert.match(s, /effectiveAt: fromLocalKeeping\(rest\.effectiveAt, zone, original\)/);
  assert.match(s, /effectiveAt: localInput\(x\.effective_at, zone\), original: x\.effective_at/);
  assert.doesNotMatch(s, /yourClock\(\)/);
  // the voice price editor moved to AI and phone, Providers (owner decision AP1): the same rule there
  const p = src("admin/aiphone/ProvidersView.jsx");
  assert.match(p, /const \[zone\] = useState\(viewerZone\);/);
  assert.match(p, /effectiveFrom: f\.effectiveFrom \? fromZoneInput\(f\.effectiveFrom, zone\) : null/);
  assert.match(p, /zoneName\(zone\)/);
});

test("PR #191 review: zone-dependent screens follow the zone they were opened in, or the one now loaded", () => {
  const purge = src("settings/panels/BusinessPurge.jsx");
  assert.match(purge, /const zone = viewerZone\(\); const opened = new Date\(\); setDialog\(\{ business: r, zone, opened/, "the purge dialog captures the zone when it opens");
  assert.match(purge, /fromZoneInputPast\(dialog\.offeredAt, dialog\.zone, dialog\.opened\)/);
  assert.match(purge, /zoneName\(dialog\.zone\)/);
  assert.match(purge, /max=\{nowLocal\(dialog\.zone\)\}/);
  assert.doesNotMatch(purge, /fromZoneInput(Past)?\([^)]*viewerZone\(\)/);

  const app = src("BusinessApp.jsx");
  assert.match(app, /setViewerZone\(null\);\s*const asked = viewerRevision\(\);/, "Workspace drops an earlier account's zone before asking for the profile");

  const mine = src("settings/PersonalPanels.jsx");
  assert.match(mine, /if \(error\) \{\s*\/\/[^\n]*\n\s*setValue\(saved\);/, "a failed save shows the saved choice again");
  assert.match(mine, /applyOwnZone\(startedBy, await signedIn\(\), z\)/, "a late save applies only for the account that made it");
  assert.doesNotMatch(mine, /setViewerZone\(z \|\| null\)/);

  const reports = src("admin/plansKit/OffersTabs.jsx");
  assert.match(reports, /dayRangeOf\(from, to, zone\)/);
  assert.match(reports, /\}, \[from, to, zone, seq\]\);/, "a new zone is a new report request");
  assert.match(reports, /pickedRange\(today, 30, picked\)/);
  assert.match(src("settings/CallingUsagePanels.jsx"), /pickedRange\(today, 29, picked\)/, "untouched default days follow the zone");
});

test("PR #191 review: the spam inbox starts again on page 1 for a new day, and late answers are dropped", () => {
  const s = src("SpamPage.jsx");
  assert.match(s, /if \(rangeKey !== fromKey\) \{ setRangeKey\(fromKey\); setPage\(0\); setPicked\(\[\]\); \}/);
  assert.match(s, /const seq = \+\+overviewSeq\.current;[\s\S]*if \(seq !== overviewSeq\.current\) return;/);
  assert.match(s, /const seq = \+\+loadSeq\.current;[\s\S]*if \(seq !== loadSeq\.current\) return;/);
});

test("PR #191 review: the waitlist offer names the business's zone even when the viewer's clock reads the same", () => {
  const s = src("WaitlistOffer.jsx");
  assert.match(s, /const labelled = `\$\{plainClock\(value, tz\)\} \$\{zoneAbbr\(tz, new Date\(value\)\)\}`;\s*return mine \? `\$\{labelled\} \(\$\{mine\}\)` : labelled;/);
});

test("PR #191 review: the table panel can seat or move a reservation just past midnight that makes the table Reserved", () => {
  assert.match(src("BusinessTables.jsx"), /\[\.\.\.\(data\.reservations \?\? \[\]\), \.\.\.\(data\.after_midnight \?\? \[\]\)\]\.filter\(\(r\) => r\.tables\.includes\(current\.name\)/);
});

test("PR #191 review: the offers report keeps only the newest answer and marks older figures while it reloads", () => {
  const s = src("admin/plansKit/OffersTabs.jsx");
  assert.match(s, /const t = seq\.ticket\(\);[\s\S]*if \(seq\.isLatest\(t\)\) setReport\(\{ data: next, key: `\$\{from\}\|\$\{to\}\|\$\{zone\}` \}\);/);
  assert.match(s, /const stale = Boolean\(data\) && \(loading \|\| report\.key !== key\);/);
  assert.match(s, /disabled=\{stale \|\| !data\?\.by_offer\?\.length\}/, "no CSV of figures for other dates");
  assert.match(s, /The figures below are for the earlier dates\./);
});

test("PR #191 review 3: the zone day, the purge default and the spam rows stay with what they were read for", () => {
  const hook = readFileSync(new URL("../src/lib/useZoneDay.js", import.meta.url), "utf8");
  assert.match(hook, /useState\(\(\) => \(\{ zone, day: zoneDay\(null, zone\) \}\)\)/, "the day is stored with its zone");
  assert.match(hook, /return dayOfZone\(stored, zone, null\);/, "a new zone's day at once");
  const purge = src("settings/panels/BusinessPurge.jsx");
  assert.match(purge, /const opened = new Date\(\); setDialog\(\{ business: r, zone, opened: opened\.toISOString\(\), offeredAt: toZoneInput\(opened, zone\)/);
  assert.match(purge, /fromZoneInputPast\(dialog\.offeredAt, dialog\.zone, dialog\.opened\)/);
  const spam = src("SpamPage.jsx");
  assert.match(spam, /setState\(\{ loading: false, rows: res\.data \?\? \[\], total: res\.count \?\? 0, key: fromKey \}\);/);
  assert.match(spam, /const rows = current \? state\.rows : \[\];\s*const loading = state\.loading \|\| !current;/, "yesterday's rows are never shown or picked under a new day");
});
