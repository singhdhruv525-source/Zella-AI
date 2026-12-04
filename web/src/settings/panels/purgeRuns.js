// Purge runs (Data retention): words for each state and what this admin is offered. Pure: tested in
// tests/purgeRuns.test.mjs. The database decides again whatever is offered here.

export const RUN_STATUS = {
  requested: ["Waiting for approvals", "warning"], approved: ["Approved by an owner", "accent"], running: ["Running", "accent"],
  files_pending: ["Removing files", "accent"], done: ["Done", "success"], failed: ["Not finished", "danger"], cancelled: ["Canceled", ""],
};

export function runActions(run, { you, owner, manage, purgeEnabled }) {
  const approvers = [run?.owner_approved_by, run?.second_approved_by].filter(Boolean);
  const mine = Boolean(you) && approvers.includes(you);
  const open = run?.status === "requested";
  // owner decision, 4 Dec 2026: one Zella Voice owner who didn't ask approves it (the server's owner flag, D-80); the
  // asker never does, and an admin who isn't an owner may ask but never approves
  const asker = Boolean(you) && run?.requested_by === you;
  // a yes recorded in the owner's place under the earlier rule may be confirmed by the same owner (review 6194759454);
  // the second place is never offered again
  const secondYes = Boolean(you) && run?.second_approved_by === you;
  return {
    approve: Boolean(manage) && Boolean(owner) && open && !secondYes && !asker,
    run: Boolean(manage) && run?.status === "approved" && mine && Boolean(purgeEnabled),
    cancel: Boolean(manage) && (open || run?.status === "approved"),
    // a file removal that stopped part way: the person who ran it or an approver removes the files still listed
    retry: Boolean(manage) && ["files_pending", "failed"].includes(run?.status) && Boolean(run?.executed_at) && Number(run?.files_left) > 0
      && (mine || (Boolean(you) && run?.executed_by === you)) && Boolean(purgeEnabled),
  };
}
