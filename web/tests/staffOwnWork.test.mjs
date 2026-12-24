// Who assigns work and whose work it is (D-91, D-231; finding R1-1): the screens leave out what the database refuses.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { canAssignWork, mayWorkOn, notYoursWords } from "../src/crm/assignee.js";

const src = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const ws = (role) => ({ role, user_id: "me" });

test("only owners, admins and managers assign", () => {
  assert.deepEqual(["owner", "admin", "manager", "staff", "viewer", undefined].map(canAssignWork), [true, true, true, false, false, false]);
});

test("staff work on their own; on nobody's only where it is allowed; viewers on nothing", () => {
  for (const role of ["owner", "admin", "manager"]) for (const who of ["me", "other", null]) assert.equal(mayWorkOn(ws(role), who), true);
  assert.deepEqual(["me", "other", null].map((w) => mayWorkOn(ws("staff"), w)), [true, false, false]);
  assert.equal(mayWorkOn(ws("staff"), null, { nobody: true }), true);
  assert.equal(mayWorkOn(ws("staff"), "other", { nobody: true }), false);
  assert.equal(mayWorkOn(ws("viewer"), "me"), false);
  assert.equal(mayWorkOn({ role: "staff" }, "me"), false, "a person not known yet is nobody's assignee");
});

test("the reason is said in words, without an id", () => {
  assert.equal(notYoursWords("callback", "x", "Sam"), "This callback is assigned to Sam. Only they, or an owner, admin or manager, can change it.");
  assert.match(notYoursWords("callback", "x"), /assigned to a team member/);
  assert.match(notYoursWords("callback", null), /Nobody is assigned to this callback yet/);
});

test("every place that assigns or closes asks first, and a refusal has words", () => {
  const cb = src("../src/BusinessCallbacks.jsx"), leads = src("../src/BusinessLeads.jsx"), tasks = src("../src/tasks/TasksHub.jsx");
  const view = src("../src/calls/CallView.jsx");
  assert.match(view, /const mayNext = next && canWrite && mayWorkOn\(workspace, next\.assigned_to\);/);
  assert.match(view, /const calling = \(\) => \{ if \(mayNext && /, "Call now never marks someone else's callback");
  assert.match(cb, /const mine = mayWorkOn\(workspace, cb\.assigned_to\);/);
  assert.match(cb, /\{!closed && !stopped && mine && \(/);
  assert.match(cb, /canAssignWork\(workspace\.role\) && <><h3/);
  assert.match(leads, /canAssignWork\(workspace\.role\) && roster\.list\.length > 0/);
  assert.match(leads, /canAssignWork\(workspace\.role\) \? \(/);
  assert.match(tasks, /const mine = \(t\) => mayWorkOn\(workspace, t\.assigned_to, \{ nobody: true \}\);/);
  assert.match(src("../src/tasks/TaskList.jsx"), /const writable = isOpen && canWrite && mine\(t\);/, "the tick and the swipe");
  assert.match(tasks, /mayChange=\{\(t\) => canWrite && mine\(t\)\}/, "a card's tick and drag");
  assert.match(tasks, /mayChange=\{opened\.status === "open" && canWrite && mine\(opened\)\}/, "everything in the open task");
  assert.match(src("../src/tasks/TaskPanel.jsx"), /canAssignWork\(workspace\.role\) \? assigneeChoices\(roster\.list, null\) : \[\{ value: workspace\.user_id, label: "Me" \}\]/, "staff add for themselves or nobody");
  assert.match(src("../src/clients/ClientPage.jsx"), /manage = canAssignWork\(workspace\.role\)/);
  assert.match(src("../src/clients/ClientPage.jsx"), /\{manage && canEdit \? <NativeSelect id="client-owner"/);
  // and what canEdit is there: the one page that opens a customer decides it by the role and the payment stop, and hands over exactly that
  const hub = src("../src/clients/ClientsHub.jsx");
  assert.match(hub, /const canEdit = workspace\.role !== "viewer" && !stopped,/);
  assert.match(hub, /const stopped = useStopped\(\)/);
  assert.equal((hub.match(/<ClientPage /g) ?? []).length, 1);
  assert.match(hub, /<ClientPage [^\n]* canEdit=\{canEdit\} /);
  assert.match(src("../src/BusinessToday.jsx"), /customer_id, assigned_to"/);
  assert.match(src("../src/BusinessShared.jsx"), /NOT_YOURS/);
});
