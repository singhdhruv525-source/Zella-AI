// Modules & features' words (ModulesKit.jsx), from modules_overview. Pure: tested in web/tests/industriesKit.test.mjs.
export function offeredWords(m, industries) {
  const n = Array.isArray(m?.offeredIn) ? m.offeredIn.length : 0;
  if (!n) return "Not offered";
  if (Number.isFinite(industries) && industries > 0) return n >= industries ? `All ${industries} industries` : `${n} of ${industries} industries`;
  return n === 1 ? "1 industry" : `${n} industries`;
}

// the three numbers on top; anything unread is said, never 0 (UX-1)
export function moduleTiles(data) {
  const mods = Array.isArray(data?.modules) ? data.modules : null;
  if (!mods) return [["Modules", "Not available"], ["Offered in every industry", "Not available"], ["Switched off somewhere", "Not available"]];
  const all = Number.isFinite(data.industries) ? mods.filter((m) => (m.offeredIn?.length ?? 0) >= data.industries).length : null;
  return [["Modules", String(mods.length)], ["Offered in every industry", all === null ? "Not available" : `${all} of ${mods.length}`],
    ["Switched off somewhere", String(mods.filter((m) => (m.hiddenIn?.length ?? 0) > 0).length)]];
}
