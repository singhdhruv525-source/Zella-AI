// Who assigns work, and whose work it is (owner decisions D-91 and D-231). The database refuses anything else
// (sql/zella_staff_own_work.sql, sql/zella_private_record_access.sql); the screens only leave out what it would refuse.
export const canAssignWork = (role) => ["owner", "admin", "manager"].includes(role);

// Staff work on what is assigned to them; owners, admins and managers on everything. `nobody`: whether staff may also work on
// an item nobody is assigned to (tasks and leads, but never a callback: staff don't claim).
export function mayWorkOn(workspace, assignedTo, { nobody = false } = {}) {
  if (canAssignWork(workspace.role)) return true;
  if (workspace.role !== "staff") return false;
  return assignedTo ? assignedTo === workspace.user_id : nobody;
}

export const notYoursWords = (what, assignedTo, name) => (assignedTo
  ? `This ${what} is assigned to ${name ?? "a team member"}. Only they, or an owner, admin or manager, can change it.`
  : `Nobody is assigned to this ${what} yet. An owner, admin or manager assigns it.`);

// The record modal's "Assigned to" choices (owners, admins and managers only, D-91): everyone who can be given work
// (not viewers), and first the record's current assignee when they are not among them (a member made a viewer, or one
// no longer listed), so the picker never shows "Nobody" for an assigned record (CodeAnt on #255).
export function assigneeChoices(list, assignee) {
  const pickable = list.filter((m) => m.role !== "viewer").map((m) => ({ value: m.user_id, label: m.name }));
  if (!assignee || pickable.some((c) => c.value === assignee)) return pickable;
  const known = list.find((m) => m.user_id === assignee);
  return [{ value: assignee, label: known?.name || "Team member" }, ...pickable];
}

// Whether a staff member's due date is read-only (Impeccable Design Review nitpick on #255): on their assigned, open,
// dated work that links to another record, the date is that link's access window, so changing or clearing it is a new
// grant that sql/zella_private_record_access.sql refuses (PRIVATE_ACCESS_GRANT), together with the rest of the form.
// Same inputs as the guard: a link field holding a record id, the form's links as they will be saved. An undated job
// may still be given a date; managers and above change dates freely.
const RECORD_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function dueLocked({ canAssign, type, record, data }) {
  if (canAssign || !record?.assigned_to || record.closed_at || record.archived_at || !record.due_at) return false;
  return (type?.fields ?? []).some((f) => f.type === "record" && RECORD_ID.test(String(data?.[f.key] ?? "")));
}
