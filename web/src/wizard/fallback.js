// Part of the setup wizard (CreateBusinessWizard.jsx). Pure: tested in tests/setupFallback.test.mjs.
// Finishing needs the fallback number (REQ-BIL-34, finishSetup): saved in E.164, and not the line that forwards to Zella
// Voice (the server checks the same; CodeAnt on #828)
export function fallbackSaved(integrations) {
  const n = String(integrations?.fallbackNumber ?? "");
  if (!/^\+\d{8,15}$/.test(n)) return false;
  const from = String(integrations?.phone?.existingNumber ?? "").replace(/\D/g, "");
  return !(from.length >= 10 && n.replace(/\D/g, "").slice(-10) === from.slice(-10));
}
