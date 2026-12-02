// Test only (tests/browser/datetime/dates.cjs): moves the stand-in's clock to ZSHIFT_TO so its sign-in tokens match the
// page clock the checks fix. Never used outside the isolated stand-in.
// Test only: moves this process's clock to ZSHIFT_TO (ISO), so the stand-in issues tokens that the page's fixed clock
// accepts. Nothing else changes; the database keeps its own clock.
const target = Date.parse(process.env.ZSHIFT_TO);
const offset = Number.isFinite(target) ? target - Date.now() : 0;
const RealDate = Date;
const now = () => RealDate.now() + offset;
globalThis.Date = class extends RealDate { constructor(...a) { super(...(a.length ? a : [now()])); } static now() { return now(); } };
