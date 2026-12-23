// The admin Settings side menu (owner, 20 Dec 2026): Settings keeps only what is platform wide, in six sections, on the
// owner's UI Kit settings page (pages/settings). /settings opens Platform; /settings/<section> opens one section.
// Pure: tested in web/tests/settingsKit.test.mjs.
export const SECTIONS = Object.freeze([
  ["platform", "Platform", "tune"],
  ["rules", "Rules", "rule"],
  ["data", "Data and privacy", "shield"],
  ["legal", "Legal", "gavel"],
  ["system", "System", "dns"],
  ["account", "Your account", "person"],
]);
const KEYS = SECTIONS.map(([k]) => k);

// The section an address opens: its own key, or Platform for /settings and anything unknown.
export const sectionFrom = (section) => (KEYS.includes(section) ? section : "platform");

// The address of a section.
export const sectionPath = (key) => (key === "platform" ? "/settings" : `/settings/${key}`);

