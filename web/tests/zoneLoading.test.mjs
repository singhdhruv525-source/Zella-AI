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
  const s = src("settings/AdminPanels.jsx");
  assert.doesNotMatch(s, /const (localInput|fromLocal) = \([^)]*\) => [^;]*viewerZone\(\)/, "no helper reads the zone at save time");
  assert.match(s, /const zone = viewerZone\(\);\s*return \{ zone, message: initial\.message \?\? "", starts: localInput\(initial\.starts_at, zone\), ends: localInput\(initial\.ends_at, zone\) \};/);
  assert.match(s, /startsAt: fromLocal\(draft\.starts, draft\.zone\)/);
  assert.match(s, /endsAt: fromLocal\(draft\.ends, draft\.zone\)/);
  assert.match(s, /yourClock\(draft\.zone\)/);
  assert.match(s, /effectiveFrom: fromLocal\(rest\.effectiveFrom, zone\)/);
  assert.match(s, /effectiveAt: fromLocal\(rest\.effectiveAt, zone\)/);
  assert.doesNotMatch(s, /yourClock\(\)/);
});
