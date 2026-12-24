// Which Settings pages a role opens (ARCHITECTURE §27; CodeAnt on #992). Staff and viewers have no business settings: they open their own
// profile and sign in, their notifications and help. A manager and up keep every page, each with its own rule. The database decides again (NN-6).
const OWN = { me: null, notifications: ["history"], help: null };   // null: every page of it
export const hasBusinessSettings = (role) => ["owner", "admin", "manager"].includes(role);
export const settingsFor = (role, registry) => (hasBusinessSettings(role) ? registry
  : Object.entries(OWN).map(([key, pages]) => { const c = registry.find((x) => x.key === key); return c && { ...c, items: pages ? c.items.filter((i) => pages.includes(i.key)) : c.items }; }).filter((c) => c?.items.length));
// the address names a real page this role can't open: said so, never "doesn't exist"
export const refusedFor = (role, registry, category, item) => {
  const has = (list) => { const c = list.find((x) => x.key === category); return Boolean(c && (!item || c.items.some((i) => i.key === item))); };
  return Boolean(category) && has(registry) && !has(settingsFor(role, registry));
};
