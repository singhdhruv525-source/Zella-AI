// BIZ-21: the page shows when Resend can go again, from the server's rule.
import test from "node:test";
import assert from "node:assert/strict";
import { RESEND_COOLDOWN_MINUTES, resendAt } from "../src/business/people.js";

test("resend cooldown mirrors the server's five minutes", () => {
  const now = new Date("2026-11-16T12:00:00Z");
  assert.equal(RESEND_COOLDOWN_MINUTES, 5);
  assert.equal(resendAt(null, now), null);
  assert.equal(resendAt("2026-11-16T11:50:00Z", now), null);
  assert.equal(resendAt("2026-11-16T11:58:00Z", now).toISOString(), "2026-11-16T12:03:00.000Z");
});

// #169 rebuild R7 (D-115): the roles an admin may give a member from the business page
import { ROLE_CHOICES, roleChoices, roleLabel } from "../src/business/people.js";

test("role choices: admin, manager, staff and viewer, never owner, never the role they have", () => {
  assert.deepEqual(ROLE_CHOICES.map(([v]) => v), ["admin", "manager", "staff", "viewer"]);
  // L2 (owner, 5 Dec 2026): the admin path makes at most a Manager; only the business owner makes an Admin (REQ-LC-06)
  assert.deepEqual(roleChoices({ role: "staff", status: "active" }).map(([v]) => v), ["manager", "viewer"]);
  // and only the business owner changes an Admin's role, down included (owner, 5 Dec 2026)
  assert.deepEqual(roleChoices({ role: "admin", status: "active" }), []);
  assert.deepEqual(roleChoices({ role: "owner", status: "active" }), []);   // owners change only by ownership transfer
  assert.deepEqual(roleChoices({ role: "viewer", status: "suspended" }).map(([v]) => v), ["manager", "staff"]);
  assert.deepEqual(roleChoices(null), []);
  assert.equal(roleLabel("manager"), "Manager");
  assert.equal(roleLabel("owner"), "Owner");
});

// #697 review (designer M1 to M3, owner-reviewer M2 and M3, UX writer M1 to M3; main's glossary, 5 Dec 2026):
// one role list with each role's line, a second confirmation when raising, and one action per row (DESIGN_SYSTEM Tables).
import { readFileSync } from "node:fs";
import { MEMBER_ROLES, humanize } from "../src/copy/labels.js";
import { isRoleRaise } from "../src/business/people.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("one role list in labels.js: Viewer, each with its one line (BRD-4, ARC-7)", () => {
  assert.deepEqual(MEMBER_ROLES.map((r) => [r.value, r.label, r.line]), [
    ["admin", "Admin", "Settings and the team."],
    ["manager", "Manager", "Money records, transcripts and approvals."],
    ["staff", "Staff", "Daily work on items assigned to them."],
    ["viewer", "Viewer", "Read only, no amounts."],
  ]);
  assert.equal(humanize("viewer"), "Viewer");
  assert.deepEqual(ROLE_CHOICES, MEMBER_ROLES.map((r) => [r.value, r.label]));
  assert.equal(roleLabel("viewer"), "Viewer");
  assert.equal(roleLabel(undefined), "");
  // the CRM's invite list reads the same list
  assert.match(src("BusinessAccess.jsx"), /import \{[^}]*MEMBER_ROLES[^}]*\} from "\.\/copy\/labels"/);
  assert.doesNotMatch(src("BusinessAccess.jsx"), /\["viewer", "View only"\]/);
});

test("no screen still says View only", () => {
  for (const f of ["BusinessAccess.jsx", "BusinessSettings.jsx", "settings/CapabilitiesPanel.jsx", "copy/labels.js"]) {
    assert.doesNotMatch(src(f), /[Vv]iew only/, f);
  }
});

test("a raise follows the role ladder viewer < staff < manager < admin (TEN-9)", () => {
  assert.equal(isRoleRaise("viewer", "admin"), true);
  assert.equal(isRoleRaise("staff", "manager"), true);
  assert.equal(isRoleRaise("admin", "manager"), false);
  assert.equal(isRoleRaise("manager", "viewer"), false);
  assert.equal(isRoleRaise("staff", ""), false);   // nothing chosen yet: no check box
  assert.equal(isRoleRaise("boss", "viewer"), true);   // a strange current role never skips the check (as the edge)
});

test("RolePicker: radio rows in a fieldset with a legend, each role's line under its name", () => {
  const p = src("business/RolePicker.jsx");
  assert.match(p, /<fieldset className="bd-role-picker"/);
  assert.match(p, /<legend>\{legend\}<\/legend>/);
  assert.match(p, /type="radio"/);
  assert.match(p, /\{r\.line\}/);
  assert.match(p, /MEMBER_ROLES/);
});

test("the role pop-up: picker, a check box only when raising, and the words the writer gave", () => {
  const t = src("business/PeopleTab.jsx");
  assert.match(t, /<RolePicker /);
  assert.doesNotMatch(t, /<option value="">Choose a role<\/option>/);
  assert.match(t, /Their role now: \$\{roleLabel\(m\.role\)\}\. The new role decides what they can see and do in this business's workspace\. Only the business owner can make someone an Admin or change an Admin's role\. An owner can only be made or changed through an ownership transfer\./);
  assert.match(t, /raising && \(/);
  assert.match(t, /I checked the business owner asked for this\./);
  // the pop-up sends the role and check box shown when Change role is pressed; only a ticked box counts
  assert.match(t, /onRun=\{d\.needsRole \? \(reason\) => d\.run\(reason, nextRole, raiseChecked\) : d\.run\}/);
  assert.match(t, /raiseChecked: isRoleRaise\(m\.role, role\) \? checked === true : undefined/);
  assert.match(t, /ready=\{[^}]*\(!raising \|\| raiseChecked\)/);
  assert.match(t, /I checked who is asking, as the identity check says\./);
  // success names the person and never reads "Role changed to ."
  assert.match(t, /roleChangedNotice\(/);
});

test("role changed notice names the person and never shows a blank role", async () => {
  const { roleChangedNotice } = await import("../src/business/people.js");
  assert.equal(roleChangedNotice("Ari Test", "manager"), "Ari Test's role changed to Manager.");
  assert.equal(roleChangedNotice("", "viewer"), "Their role changed to Viewer.");
  assert.equal(roleChangedNotice("Ari Test", undefined), "Ari Test's role changed.");
});

test("Members rows: every action in the row's more_horiz menu, everyday action first, and no Deactivate for the only owner", () => {
  const t = src("business/PeopleTab.jsx");
  // the owner-approved density (compare/differences.md, 13 Dec 2026): Change role, the only owner's and an Admin's
  // reasons and the Added date move into the kit's row menu; the destructive item stays last
  assert.match(t, /\.\.\.\(roleChoices\(m\)\.length > 0 \? \[\{ key: "role", label: "Change role"[^\n]*run: \(\) => openRole\(m\) \}\] : \[\]\)/);
  assert.match(t, /<RowMenu label=\{`More for \$\{m\.name \|\| "this member"\}`\} items=\{memberMenu\(m\)\} \/>/);
  assert.match(t, /Only owner/);
  // the only owner's menu never offers Deactivate (CodeAnt on #816: the label alone didn't prove it)
  assert.match(t, /\.\.\.\(\["active", "suspended"\]\.includes\(m\.status\) && !onlyActiveOwner\(data\.members, m\) \? \[\{ key: "status", label: m\.status === "active" \? "Deactivate"/);
  const kit = src("business/kit.jsx");
  assert.match(kit, /<Icon name="more_horiz" size="sm" \/>/);
  assert.match(kit, /variant=\{it\.danger \? "destructive" : "default"\}/);
});

test("onlyOwner: the only active owner can't be deactivated, so its row doesn't offer it", async () => {
  const { onlyActiveOwner } = await import("../src/business/people.js");
  const a = { user_id: "a", role: "owner", status: "active" }, b = { user_id: "b", role: "owner", status: "suspended" }, c = { user_id: "c", role: "staff", status: "active" };
  assert.equal(onlyActiveOwner([a, b, c], a), true);
  assert.equal(onlyActiveOwner([a, { ...b, status: "active" }, c], a), false);
  assert.equal(onlyActiveOwner([a, c], c), false);
});

test("Members states are a word in the kit's status badge (UX-14), never colour alone; two step unknown says so", () => {
  const t = src("business/PeopleTab.jsx");
  // the kit's StatusBadge replaces DotText (DESIGN_SYSTEM.md rewritten 13 Dec 2026, part StatusBadge: always a word)
  assert.match(t, /<StatusBadge tone=\{m\.status === "active" \? "success" : "neutral"\}>\{humanize\(m\.status\) \|\| "Not known"\}<\/StatusBadge>/);
  assert.match(t, /m\.two_step === true \? <StatusBadge tone="success">On<\/StatusBadge> : m\.two_step === false \? <StatusBadge tone="warning">Off<\/StatusBadge> : <span className="tw:text-muted-foreground">Not known<\/span>/);
  assert.doesNotMatch(t, /<Pill tone=\{m\.status/);
});

test("an Admin row has no Change role and says why (only the business owner changes an Admin)", () => {
  const t = src("business/PeopleTab.jsx");
  // in the row menu now: a disabled item with the reason (owner-approved density, 13 Dec 2026)
  assert.match(t, /m\.role === "admin" \? \[\{ key: "admin", label: "Set by the owner", detail: "Only the business owner can change an Admin's role\.", disabled: true \}\] : \[\]/);
  assert.match(t, /Only the business owner can make someone an Admin or change an Admin's role\./);
});
