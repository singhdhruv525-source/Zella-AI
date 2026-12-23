// What a business sees when its AI receptionist can't be served or synced (owner decision 5 Dec 2026, D-107): one plain
// apology, never the technical reason. The reason can quote AI model settings (D-96), so only Zella Voice admins see it
// (admin AI and phone pages, through owner-provision-business); the database no longer sends it to members
// (sql/zella_receptionist_problem_privacy.sql).
export const RECEPTIONIST_PROBLEM = "Sorry, Zella Voice has a technical issue with your receptionist. We're working to fix it as soon as possible.";

// Said instead when the status couldn't be read and the versions list doesn't show a failure: never silence, since the
// list holds only the 20 newest versions and never says whether a call couldn't be served (CodeAnt nitpick on #291).
export const RECEPTIONIST_UNCHECKED = "Couldn't check whether calls can use your receptionist. Try again.";

// What the Versions panel says about the receptionist: the apology, the "couldn't check" line, or null (nothing wrong).
// `status` is zella_assistant_delivery_status (the flag and when, never the reason), or null when it didn't load.
// When it loaded it decides alone (CodeAnt nitpick on #291): it reads the version calls use now and the last delivery in
// one call, so a failed version the list (read separately) still shows after its replacement went live never brings a
// false apology. The apology then shows when that version couldn't be used, or when the last call couldn't be served and
// none has been served since. When the status didn't load, the list is the fallback: its published version failed, the
// apology; anything else, the "couldn't check" line. Only owners, admins and managers open the receptionist editor that
// shows it (MANAGE in BusinessReceptionist.jsx); staff and viewers never load either.
export function receptionistProblem(versions, status = null) {
  if (status) {
    if (status.version?.sync_status === "failed") return RECEPTIONIST_PROBLEM;
    const problemAt = microseconds(status.last_problem?.at);
    const servedAt = microseconds(status.last_served_at);
    return Number.isFinite(problemAt) && !(servedAt > problemAt) ? RECEPTIONIST_PROBLEM : null;
  }
  const published = (versions ?? []).find((v) => v.status === "published");
  return published?.sync_status === "failed" ? RECEPTIONIST_PROBLEM : RECEPTIONIST_UNCHECKED;
}

// What the receptionist editor says about calls, from its two separate reads (CodeAnt on #291: a failed versions read
// stopped the editor before the status it had read could show). `status` is zella_assistant_delivery_status when it
// loaded (`statusFailed` when it didn't); `versions` the versions list when it loaded (`versionsFailed` when it didn't).
// A status that loaded decides alone, whatever happened to the list. When it failed, the list is the fallback, and with
// both failed it is the "couldn't check" line. Nothing is said while a read it still needs is loading. useLoad keeps the
// last data when a reload fails, so a read whose latest refresh failed is stale and never decides (CodeAnt on #291): an
// old "all fine" would hide a problem that started since, and an old apology would outlive its fix.
export function editorProblem({ status = null, statusFailed = false, versions = null, versionsFailed = false }) {
  if (!statusFailed) return status ? receptionistProblem(null, status) : null;
  if (versionsFailed) return RECEPTIONIST_UNCHECKED;
  return versions ? receptionistProblem(versions, null) : null;
}

// The notice's look (Impeccable Design Review nitpick on #291): the apology says the receptionist has failed, so it is
// the danger banner (.ba-banner.error); the "couldn't check" line keeps the default banner's warning colours.
const LOOK = { failed: { className: "ba-banner error ba-problem-notice" }, unchecked: { className: "ba-banner ba-problem-notice" } };
export const problemNoticeClass = (text) => (text === RECEPTIONIST_PROBLEM ? LOOK.failed : LOOK.unchecked).className;

// Whether the editor's notice offers its own Try again (CodeAnt nitpick on #291): when the status read failed, the
// notice says "Try again", but the page's error banner, which has the button, shows only when the versions read failed.
// So the notice offers it whenever the status failed and that banner doesn't already offer one.
export const statusRetry = ({ statusFailed = false, versionsFailed = false } = {}) => statusFailed && !versionsFailed;

// A database time to microseconds since 1970 (NaN when unreadable). The database sends microseconds and Date.parse keeps
// only milliseconds, so a call served less than a millisecond after the problem would compare equal (CodeAnt on #291).
// Below 2^53 for any date before the year 287396, so the sum is exact.
function microseconds(at) {
  const m = /^([^.]+?)(?:\.(\d+))?([Zz]|[+-]\d{2}(?::?\d{2})?)?$/.exec(typeof at === "string" ? at.trim() : "");
  if (!m) return NaN;
  const ms = Date.parse(m[1] + (m[3] ?? ""));
  return Number.isFinite(ms) ? ms * 1000 + Number((m[2] ?? "").slice(0, 6).padEnd(6, "0")) : NaN;
}
