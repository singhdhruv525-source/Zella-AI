// The record modal's "Assigned to" choices (owners, admins and managers only, D-91): everyone who can be given work
// (not viewers), and first the record's current assignee when they are not among them (a member made a viewer, or one
// no longer listed), so the picker never shows "Nobody" for an assigned record (CodeAnt on #255).
export function assigneeChoices(list, assignee) {
  const pickable = list.filter((m) => m.role !== "viewer").map((m) => ({ value: m.user_id, label: m.name }));
  if (!assignee || pickable.some((c) => c.value === assignee)) return pickable;
  const known = list.find((m) => m.user_id === assignee);
  return [{ value: assignee, label: known?.name || "Team member" }, ...pickable];
}
