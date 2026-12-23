// Who may do what on the Knowledge base page (owner, 9 Dec 2026, D-276: "Owner/admin/manager only"). Only an owner,
// admin or manager approves an answer (puts it where the receptionist reads it); staff draft and suggest answers for
// them; a viewer reads. The database enforces the same rule (sql/zella_knowledge_cap.sql, zella_knowledge_cap): this
// only keeps the page from offering what the server refuses.
export const APPROVE_ROLES = ["owner", "admin", "manager"];
export const SUGGEST_ROLES = ["staff"];

export function knowledgeAccess(role) {
  const approve = APPROVE_ROLES.includes(role);
  return { approve, suggest: approve || SUGGEST_ROLES.includes(role) };
}

// The buttons one answer offers: edit, approve (a draft), retry (a failed check), remove.
export function itemActions(role, item) {
  const { approve, suggest } = knowledgeAccess(role);
  if (approve) {
    return ["edit", ...(item.status === "draft" ? ["approve"] : []), ...(item.status === "failed" ? ["retry"] : []), "remove"];
  }
  // staff change only drafts: editing an approved answer sends it to be checked again, which is an approval
  if (suggest && item.status === "draft") return ["edit"];
  return [];
}

// The buttons a caller's unanswered question offers.
export function gapActions(role) {
  const { approve, suggest } = knowledgeAccess(role);
  if (approve) return ["answer", "dismiss"];
  return suggest ? ["suggest"] : [];
}
