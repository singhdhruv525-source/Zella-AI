// What a business sees when its AI receptionist can't be served or synced (owner decision 5 Dec 2026, D-107): one plain
// apology, never the technical reason. The reason can quote AI model settings (D-96), so only Zella Voice admins see it
// (admin AI and phone pages, through owner-provision-business); the database no longer sends it to members
// (sql/zella_receptionist_problem_privacy.sql).
export const RECEPTIONIST_PROBLEM = "Sorry, Zella Voice has a technical issue with your receptionist. We're working to fix it as soon as possible.";

// The apology when the version calls use now (the published one) couldn't be used; otherwise null.
export function receptionistProblem(versions) {
  const published = (versions ?? []).find((v) => v.status === "published");
  return published?.sync_status === "failed" ? RECEPTIONIST_PROBLEM : null;
}
