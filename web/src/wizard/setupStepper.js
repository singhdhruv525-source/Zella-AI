// Create a business: what the steps across the top say (owner-approved mock-up, 14 Dec 2026; the kit's Stepper). One
// item per setup group, from railGroups' items, whose states are the server's (done, optional, failed, todo).

// A group: current when its step is open, attention when a step needs the admin, done when every step is done or
// optional (and at least one is done), else not yet. target: the step a click opens: the failed one when a step needs
// the admin (CodeAnt on #829), else the first step to do, else the first optional one.
export function groupView(group) {
  const items = group.items ?? [];
  const isCurrent = items.some((i) => i.current);
  const failed = items.some((i) => i.state === "failed");
  const done = items.filter((i) => i.state === "done").length;
  const allSettled = items.length > 0 && done > 0 && items.every((i) => i.state === "done" || i.state === "optional");
  const state = isCurrent ? "current" : failed ? "attention" : allSettled ? "done" : "todo";
  // a step to do comes before an optional one (optional counts as settled; CodeAnt on #837)
  const target = items.find((i) => i.state === "failed") ?? items.find((i) => i.state !== "done" && i.state !== "optional")
    ?? items.find((i) => i.state === "optional") ?? items[0] ?? null;
  return { name: group.name, items, state, failed, done, settled: allSettled, total: items.length, target, locked: !target || Boolean(target.disabled) };
}

// The line under a group's name: words, never only a color (UX-14).
export function groupNote(g) {
  if (g.failed) return "Needs you";
  if (g.settled) return "Done";   // every step done or optional: the words agree with the tick
  if (g.total === 1) return g.done ? "Done" : "1 step";   // the approved mock-up's words
  return `${g.done} of ${g.total} done`;
}
