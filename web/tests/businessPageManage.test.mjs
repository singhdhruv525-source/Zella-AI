// The business page as the place to run a business (29 Nov 2026 admin review): Billing and Support tabs, Edit buttons
// that open the matching setup step, and the Manage menu in the header.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DETAIL_TABS } from "../src/business/tabs.js";
import { WIZARD_STEPS, setupPath, wizardStepFromPath } from "../src/wizardProgress.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("Billing is a tab right after Overview; Support tickets are inside Activity and support (owner, 20 Dec 2026)", () => {
  assert.deepEqual(DETAIL_TABS.slice(0, 2).map((t) => t.slug), ["overview", "billing"]);
  assert.ok(!DETAIL_TABS.some((t) => t.slug === "support"));
  assert.equal(DETAIL_TABS.find((t) => t.slug === "activity").label, "Activity and support");
  const page = src("BusinessDetails.jsx");
  assert.match(page, /billing: BillingTab, configuration:/);
  assert.doesNotMatch(page, /SupportTab/);
  // the tickets render inside Activity and support for every admin who can open the business
  const act = src("business/ActivityTab.jsx");
  assert.match(act, /\{activityShown && <ActivityPart data=\{props\.data\} \/>\}\s*<SupportTab \{\.\.\.props\} \/>/);
});

test("a setup address can name a step; anything else opens where setup resumes", () => {
  for (const s of WIZARD_STEPS) assert.equal(wizardStepFromPath(s.key), s.key);
  for (const bad of [undefined, null, "", "setup", "Plan", "../plan", "billing"]) assert.equal(wizardStepFromPath(bad), null, String(bad));
  const id = "0b2f6a4e-1c3d-4e5f-8a9b-0c1d2e3f4a5b";
  assert.equal(setupPath(id, "plan"), `/businesses/${id}/setup/plan`);
  assert.equal(setupPath(id), `/businesses/${id}/setup`);
  assert.equal(setupPath(id, "nonsense"), `/businesses/${id}/setup`);
});

test("the shell reads the step from the address and the wizard opens at it", () => {
  const dash = src("OwnerDashboard.jsx");
  assert.match(dash, /route\.wizard = \{ businessId: second, step: wizardStepFromPath\(fourth\) \}/);
  assert.match(dash, /setupPath\(next\.businessId, next\.step\)/);
  assert.match(dash, /startStep=\{wizard\.step\}/);
  assert.match(dash, /onOpenSetup=\{\(id, step\) => setWizard\(\{ businessId: id, step \}\)\}/);
  const wizard = src("CreateBusinessWizard.jsx");
  // the Edit button's (or the address's) step wins and opens once it is listed (namedStep); resume applies only when no
  // step is named; otherwise a draft reopens at savedResume, the step the Businesses list names (owner decision 4 Dec 2026)
  assert.match(wizard, /if \(startStep\) setWantStep\(startStep\);[^\n]*\n\s+else await resumeTo\(next, id\);/);
  assert.match(wizard, /const i = namedStep\(STEPS, want, locationsKnown\);/);
  assert.match(wizard, /if \(\["testing", "ready", "active"\]\.includes\(next\.onboardingStatus\)\) \{ setStep\(RESUME_STEP\[next\.onboardingStatus\] \?\? 0\); return; \}/);
  assert.match(wizard, /setStep\(STEP\[resumeOf\(next, plan\)\] \?\? 0\);/);
});

test("Edit buttons: only with businesses.manage, once setup is finished, never on a canceled business; a live one confirms first", () => {
  const page = src("BusinessDetails.jsx");
  // the same gate; kit: the Overview's kit cards draw the kit's outline button (owner-approved mock-up, 13 Dec 2026)
  assert.match(page, /const edit = \(step, text = "Edit", kit = false\) => \(canManage && !isCancelled && setupDone/);
  assert.match(page, /if \(isLive\) setPending\("editLive"\); else onOpenSetup\(id, step\)/);
  assert.match(page, /onOpenSetup\(b\.id, setupStep\)/);   // the live confirm keeps the step
  // every step an Edit button names is a real wizard step
  const keys = new Set(WIZARD_STEPS.map((s) => s.key));
  for (const f of ["business/OverviewTab.jsx", "business/ReceptionistTab.jsx", "business/PhoneTab.jsx"]) {
    // the AI receptionist tab names its step as editButton's second argument (a live business edits there instead)
    const steps = [...src(f).matchAll(/edit\("([a-z]+)"/g), ...src(f).matchAll(/editButton\("[a-z]+", "([a-z]+)"\)/g)].map((m) => m[1]);
    assert.ok(steps.length > 0, f);
    for (const s of steps) assert.ok(keys.has(s), `${f}: ${s}`);
  }
  // owner, 20 Dec 2026 (D-290): Billing offers no admin plan change; the plan is chosen in setup
  assert.doesNotMatch(src("business/BillingTab.jsx"), /"Change plan"|"Choose a plan"|edit\("plan"/);
  // CRM setup was removed from the wizard (owner, 16 Dec 2026): the Terminology section has no Edit that would open it
  assert.doesNotMatch(src("business/ConfigurationTab.jsx"), /edit\("/);
});

test("Manage menu: lifecycle actions in the header, only with businesses.lifecycle, through the same confirm dialogs", () => {
  const page = src("BusinessDetails.jsx");
  assert.match(page, /const manageItems = !isCancelled && canLifecycle \? \[/);
  for (const k of ["reactivate", "suspend", "undo", "cancel"]) assert.match(page, new RegExp(`run: \\(\\) => setPending\\("${k}"\\)`), k);
  // Manage sits in the header card's more menu (owner-approved kit mock-up, 13 Dec 2026), after Refresh; every item is off
  // while an action saves
  assert.match(page, /const menu = \[\{ key: "refresh", [^\n]*run: refresh \}, \.\.\.manageItems\];/);
  assert.match(page, /<BusinessHeader [\s\S]*?menu=\{menu\} busy=\{busy\}/);
  const header = src("business/BusinessHeader.jsx");
  // the more menu always holds Refresh and holds Manage only with businesses.lifecycle, so its name is neutral
  // (CodeAnt on #804): a read only admin is never told it manages the business
  assert.match(header, /aria-label="More actions"/);
  assert.doesNotMatch(header, /Manage this business/);
  assert.match(header, /<DropdownMenuItem variant=\{it\.danger \? "destructive" : "default"\} disabled=\{busy \|\| it\.disabled\} onSelect=\{it\.run\}/);
  assert.doesNotMatch(src("business/OverviewTab.jsx"), /Manage business/);
  const menu = src("business/ManageMenu.jsx");
  for (const attr of ['aria-haspopup="menu"', "aria-expanded={open}", 'role="menu"', 'role="menuitem"', '"Escape"', "ArrowDown", "Home", "End"]) assert.ok(menu.includes(attr), attr);
});

test("Billing tab: invoices filtered to this business on the server, shown only with billing.view", () => {
  // the redesigned tab (owner decision MA5): one invoices and payments list, read from the server for this business
  const tab = src("business/BillingTab.jsx");
  assert.match(tab, /const viewer = Boolean\(can\?\.\("billing\.view"\)\);/);
  // the kit's empty block (owner-approved mock-up, 13 Dec 2026), the same words and gate
  assert.match(tab, /if \(!viewer\) return <Section flush title="Billing"><EmptyBlock icon="lock" title="Billing is shown to admins who can see billing\.">/);
  assert.match(tab, /rpc\("zella_admin_billing_payments", \{ p_business_id: businessId, p_state: state, p_limit: PAGE, p_offset: offset \}\)/);
  assert.match(tab, /const manager = Boolean\(can\?\.\("billing\.manage"\)\);/);
  assert.match(tab, /action=\{manager && <GrantPack/);
  const records = src("admin/BillingRecords.jsx");
  assert.match(records, /p_business_id: businessId/);
});

test("Support tab: the newest tickets with the Support page's own words", () => {
  const tab = src("business/SupportTab.jsx");
  assert.match(tab, /from "\.\.\/supportLabels"/);
  assert.match(src("SupportTickets.jsx"), /from "\.\/supportLabels"/);
  // the kit's outline Button (owner-approved mock-up, 13 Dec 2026), behind the same permission
  assert.match(tab, /can\?\.\("support\.manage"\) && <Button type="button" variant="outline" size="sm" onClick=\{\(\) => navigate\("\/support"\)\}>Open Support<\/Button>/);
});

test("Manage menu: Shift+Tab back to Manage closes it; a click on Manage closes it once (CodeRabbit, PR #155)", () => {
  const menu = src("business/ManageMenu.jsx");
  assert.match(menu, /onPointerDown=\{\(\) => \{\n\s+pressing\.current = true;/);
  // a press released off the button (no click) forgets the press and closes the menu; both listeners go after one end
  assert.match(menu, /document\.removeEventListener\("pointerup", end\);\n\s+document\.removeEventListener\("pointercancel", end\);/);
  assert.match(menu, /if \(e\.type === "pointercancel" \|\| !button\.current\?\.contains\(e\.target\)\) setOpen\(false\);/);
  assert.match(menu, /if \(e\.relatedTarget === button\.current && pressing\.current\) return;/);
});

test("an automation's Set up opens the Automations step only once setup is finished (CodeRabbit, PR #155)", () => {
  const tab = src("business/AutomationsTab.jsx");
  assert.match(tab, /setupDone \? onOpenSetup\(b\.id, "automations"\) : onOpenSetup\(b\.id\)/);
  assert.match(src("BusinessDetails.jsx"), /address, setupDone, can, edit,/);
});

test("a setup address with another step opens that step (the wizard is keyed by business and step)", () => {
  assert.match(src("OwnerDashboard.jsx"), /key=\{`\$\{wizard\.businessId \?\? "new"\}:\$\{wizard\.step \?\? ""\}`\}/);
});

test("the suspend confirm shows the business's real state now: a draft is Not live, never Live", () => {
  const page = src("BusinessDetails.jsx");
  assert.doesNotMatch(page, /before: \["Business", "Live", "Suspended"\]/);
  assert.match(page, /before: \["Business", stateNow, "Suspended"\]/);
  assert.match(page, /const stateNow = isCancelled \? "Canceled" : isSuspended \? "Suspended" : isLive \? "Live" : "Not live";/);
});

// review 6176095590: Go back in a business action's side panel closes the way Escape and Close do, so a typed reason
// opens the unsaved guard first; a clean panel still closes at once
test("a business action's Go back goes through the unsaved guard and waits while saving", () => {
  const s = src("BusinessDetails.jsx");
  assert.match(s, /<CloseButton disabled=\{busy\}>Go back<\/CloseButton>/);
  assert.doesNotMatch(s, /onClick=\{\(\) => \{ setPending\(null\); setReason\(""\); \}\} disabled=\{busy\}>Go back/);
});

test("a business action that fails says so inside its pop-up, and the reason waits while it saves (review of PR 182)", () => {
  const page = src("BusinessDetails.jsx");
  // the failure goes to the pop-up's own error, not the page error under the open pop-up
  const run = page.slice(page.indexOf("async function runAction"), page.indexOf("if (loading && !data)"));
  assert.match(run, /setActionError\(""\);/, "a new try clears the last failure");
  assert.match(run, /catch \(err\) \{\s*setActionError\(friendlyError\(err\)\);\s*\}/, "a failure is shown in the pop-up");
  assert.doesNotMatch(run, /setError\(friendlyError\(err\)\)/, "the failure is no longer shown only behind the pop-up");
  const popup = page.slice(page.indexOf("{action && ("), page.indexOf("</Popup>", page.indexOf("{action && (")));
  assert.match(popup, /\{actionError && <Alert tone="d" title="Not done">\{actionError\}<\/Alert>\}/, "the error is inside the open pop-up");
  assert.match(popup, /onClose=\{\(\) => \{ setPending\(null\); setReason\(""\); setActionError\(""\); \}\}/, "closing it clears the failure");
  assert.match(popup, /<textarea rows=\{2\} value=\{reason\} disabled=\{busy\}/, "the reason can't change after it was sent");
});

// CodeAnt on #697 (P2): a row's overflow menu stays inside the window. Below its button when it fits; above it when it
// doesn't and there is more room above; otherwise pinned 8 px inside the window's edge (UX-21, UX-17).
test("a row menu opens below its button when it fits, above when it doesn't, and never off screen", async () => {
  const { menuTop } = await import("../src/business/tabs.js");
  const btn = (top, bottom) => ({ top, bottom });
  assert.equal(menuTop(btn(100, 132), 120, 800), 136);                     // room below: 4 px under the button
  assert.equal(menuTop(btn(700, 732), 120, 800), 576);                     // near the bottom: flips above (700 - 4 - 120)
  assert.equal(menuTop(btn(60, 92), 760, 800), 32);                        // taller than either side: pinned inside
  assert.ok(menuTop(btn(780, 812), 300, 800) + 300 <= 800 - 8);           // button half off screen: still inside
  assert.ok(menuTop(btn(-20, 12), 300, 800) >= 8);                        // button above the top: still inside
  assert.equal(menuTop(btn(100, 132), 0, 800), 136);                       // not measured yet: below, as before
  const comp = src("business/ManageMenu.jsx");
  assert.match(comp, /menuTop\(/, "the Manage menu places the row menu with menuTop");
});
