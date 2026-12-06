// What a business sees when its AI receptionist can't be served or synced (owner decision 5 Dec 2026, D-107): one plain
// apology, never the technical reason. The reason can quote AI model settings (D-96), so only Zella Voice admins see it
// (admin AI and phone pages, through owner-provision-business); the database no longer sends it to members
// (sql/zella_receptionist_problem_privacy.sql).
export const RECEPTIONIST_PROBLEM = "Sorry, Zella Voice has a technical issue with your receptionist. We're working to fix it as soon as possible.";

// The apology when the version calls use now (the published one) couldn't be used, or when the last call couldn't be
// served and none has been served since; otherwise null. `status` is zella_assistant_delivery_status (the flag and when,
// never the reason); without it (it didn't load) the versions list decides. Only owners, admins and managers open the
// receptionist editor that shows it (MANAGE in BusinessReceptionist.jsx); staff and viewers never load either.
export function receptionistProblem(versions, status = null) {
  const published = (versions ?? []).find((v) => v.status === "published");
  if (published?.sync_status === "failed" || status?.version?.sync_status === "failed") return RECEPTIONIST_PROBLEM;
  const problemAt = Date.parse(status?.last_problem?.at ?? "");
  const servedAt = Date.parse(status?.last_served_at ?? "");
  return Number.isFinite(problemAt) && !(servedAt > problemAt) ? RECEPTIONIST_PROBLEM : null;
}
