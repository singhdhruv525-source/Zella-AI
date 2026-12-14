// Create a business, step 2: the documents as rows (approved mock-up, 14 Dec 2026), the owner's photo ID first. Only
// the photo ID is needed, before the business goes live (D-296); the others are optional. Each row says where it stands
// in words (UX-14) and has one upload button.
const STATUS = { pending_review: ["neutral", "Waiting for review"], verified: ["success", "Verified"], rejected: ["danger", "Rejected"] };

export const DOC_ROWS = [
  { kind: "owner_identity", label: "Owner's photo ID", needed: true, upload: "Upload photo ID", icon: "badge",
    hint: "Required before the business goes live. The owner verifies it after the invitation; you can upload it for them now." },
  { kind: "business_registration", label: "Business registration", upload: "Upload registration", icon: "description",
    hint: "Optional. Not every small business has one." },
  { kind: "tax_registration", label: "Tax registration", upload: "Upload tax registration", icon: "description",
    hint: "Optional. The IRS letter with the business's EIN (CP 575 or 147C)." },
  { kind: "professional_license", label: "Professional or trade license", upload: "Upload license", icon: "description",
    hint: "Optional. For licensed trades and professions." },
];

// [tone, words] for a row: its document's review status, or, with none uploaded, whether it is needed
export function docRowStatus(row, doc) {
  if (doc) return STATUS[doc.status] ?? ["neutral", "Status unknown"];
  return row.needed ? ["warning", "Not uploaded yet"] : ["neutral", "Not uploaded"];
}

// What Review says about the uploaded documents: rejected when one is (never "waiting for review"; CodeAnt nitpick on
// #837), waiting while one is, else verified (also with none uploaded: nothing waits). docs: [{ doc: { status } }]
export function documentState(docs) {
  if (docs.some((d) => d.doc?.status === "rejected")) return "rejected";
  return docs.every((d) => d.doc?.status === "verified") ? "verified" : "waiting";
}
