// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { EmailField, PhoneField } from "../formFields";
import { useState } from "react";
import { supabase } from "../supabase";
import { Icon } from "../BusinessUI";
import { DOCUMENT_KINDS, DOCUMENT_MAX_BYTES, DOCUMENT_TYPES } from "../onboardingConfig";
import { callOwnerFunction } from "./api";
import { Badge, Field, Section } from "./fields";
import { DOC_STATUS } from "./options";
import { CHECKS, checksComplete, decideError, listOutdated } from "../admin/verification.js";
import { reasonReady, reviewRequest } from "./documentReview";

// The invitation's stored status, in words people read
const INVITATION_WORDS = { pending: "Not sent yet", sent: "Sent", accepted: "Accepted", failed: "Not sent", revoked: "Canceled", cancelled: "Canceled", expired: "Expired" };

export function OwnerStep({ value, onChange, invitation, showErrors }) {
  const set = (key) => (event) => onChange({ ...value, [key]: event.target.value });
  const sent = invitation && ["sent", "accepted"].includes(invitation.status);

  return (
    <Section
      title="Business owner"
      description="The owner gets their own login to this business's workspace."
      aside={invitation && <Badge tone={invitation.status === "failed" ? "danger" : sent ? "success" : "neutral"}>Invitation: {INVITATION_WORDS[invitation.status] ?? "Status unknown"}</Badge>}
    >
      <div className="owner-form-grid">
        <Field label="Owner full name" hint="As on their photo ID" required>
          <input value={value.name} onChange={set("name")} placeholder="Full name"
            aria-invalid={showErrors && !value.name.trim()} aria-describedby={showErrors && !value.name.trim() ? "wiz-error" : undefined} />
        </Field>
        <Field label="Owner email" required bare hint={sent ? "Already invited, so the email can't be changed here." : "They sign in with this; the invitation goes here"}>
          <EmailField label="Owner email" value={value.email} onChange={(email) => onChange({ ...value, email })} placeholder="owner@business.com" disabled={sent} required showErrors={showErrors} />
        </Field>
        <Field label="Owner phone" hint="Optional. For urgent alerts" bare>
          <PhoneField value={value.phone} onChange={(phone) => onChange({ ...value, phone })} showErrors={showErrors} label="Owner phone" usOnly />
        </Field>
      </div>
      <div className="wiz-note">
        The invitation email is sent when you finish setup on the Review step, not now.
        {invitation?.last_error && <><br />The last invitation didn't go through. Finishing setup sends it again.</>}
      </div>
    </Section>
  );
}

// onRefresh: reloads the documents from the server (a refused review shows the decision someone else made)
export function DocumentsSection({ businessId, documents, available, onChange, onRefresh }) {
  const [busy, setBusy] = useState("");
  const [problem, setProblem] = useState("");
  const [rejecting, setRejecting] = useState(null);
  const [note, setNote] = useState("");
  const [verifying, setVerifying] = useState(null); // the document whose checklist is open
  const [checks, setChecks] = useState({});
  const byKind = Object.fromEntries(documents.map((d) => [d.kind, d]));

  if (!available) {
    return (
      <Section title="Verification documents" description="The business's registration and the owner's photo ID.">
        <div className="wiz-note" title="Needs sql/zella_onboarding.sql">
          Document storage isn't switched on yet. Ask the Zella Voice team to switch it on, then upload the documents here.
          Until then, setup can be finished without them.
        </div>
      </Section>
    );
  }

  async function upload(kind, file) {
    setProblem("");
    if (!file) return;
    if (!DOCUMENT_TYPES.includes(file.type)) return setProblem("This file type can't be uploaded. Nothing was saved. Upload a PDF, JPG, PNG, WEBP or HEIC file.");
    if (file.size > DOCUMENT_MAX_BYTES) return setProblem("This file is larger than 10 MB. Nothing was saved. Upload a smaller file.");
    setBusy(kind);
    try {
      const meta = { businessId, kind, fileName: file.name, mimeType: file.type, size: file.size };
      const { path, token } = await callOwnerFunction("setup_document_upload_url", meta);
      const { error } = await supabase.storage.from("business-documents").uploadToSignedUrl(path, token, file, { contentType: file.type });
      if (error) { console.error("Document upload failed", error); throw new Error("The file didn't upload. Nothing was saved. Try again."); }
      const { document } = await callOwnerFunction("setup_document_confirm", { ...meta, path });
      onChange([document, ...documents.filter((d) => d.kind !== kind)]);
    } catch (err) {
      setProblem(err.message);
    } finally {
      setBusy("");
    }
  }

  async function view(doc) {
    setProblem("");
    try {
      const { url } = await callOwnerFunction("document_view", { documentId: doc.id });
      window.open(url, "_blank", "noopener,noreferrer");
    } catch (err) {
      setProblem(err.message);
    }
  }

  // the same checklist and reason rules as the Verification desk (admin/verification.js); refusals in its words
  async function review(doc, status) {
    const body = reviewRequest(doc, status, checks, note);
    if (!body) return;
    setProblem("");
    setBusy(doc.kind);
    try {
      const { document } = await callOwnerFunction("document_review", body);
      onChange(documents.map((d) => (d.id === doc.id ? document : d)));
      setRejecting(null);
      setVerifying(null);
      setChecks({});
      setNote("");
    } catch (err) {
      setProblem(decideError(err));
      // someone decided (or replaced, or removed) the document first: show their decision, so a retry isn't refused again
      if (listOutdated(err)) {
        setRejecting(null);
        setVerifying(null);
        setChecks({});
        setNote("");
        await onRefresh?.().catch(() => {});
      }
    } finally {
      setBusy("");
    }
  }

  return (
    <Section
      title="Verification documents"
      description="Proof that the business is real and that the person registering it may act for it. Files are private: only Zella Voice admins can open them, through a link that expires after a minute."
      aside={<Badge tone={DOCUMENT_KINDS.filter((k) => k.required).every((k) => byKind[k.kind] && byKind[k.kind].status !== "rejected") ? "success" : "neutral"}>
        {DOCUMENT_KINDS.filter((k) => k.required && byKind[k.kind] && byKind[k.kind].status !== "rejected").length} of {DOCUMENT_KINDS.filter((k) => k.required).length} required uploaded
      </Badge>}
    >
      {problem && <div className="owner-form-error" role="alert">{problem}</div>}
      <div className="wiz-docs">
        {DOCUMENT_KINDS.map((k) => {
          const doc = byKind[k.kind];
          const [tone, label] = doc ? DOC_STATUS[doc.status] ?? ["neutral", doc.status] : [k.required ? "danger" : "neutral", k.required ? "Required" : "Optional"];
          return (
            <div key={k.kind} className={`wiz-doc ${doc ? `has ${doc.status}` : ""}`}>
              <div className="wiz-doc-main">
                <span className="wiz-doc-icon" aria-hidden="true"><Icon name={k.kind === "owner_identity" ? "badge" : "description"} /></span>
                <div>
                  <strong>{k.label}{k.required ? " *" : ""}</strong>
                  <small>{doc ? `${doc.file_name}, ${Math.max(1, Math.round(doc.size_bytes / 1024))} KB` : k.hint}</small>
                  {doc?.status === "rejected" && doc.review_note && <small className="wiz-doc-note">Rejected: {doc.review_note}</small>}
                </div>
                <Badge tone={tone}>{label}</Badge>
              </div>
              <div className="wiz-doc-actions">
                <label className={`owner-secondary-button wiz-upload ${busy === k.kind ? "busy" : ""}`}>
                  <input type="file" accept={DOCUMENT_TYPES.join(",")} disabled={Boolean(busy)} onChange={(e) => { upload(k.kind, e.target.files?.[0]); e.target.value = ""; }} />
                  {busy === k.kind ? "Uploading…" : doc ? "Replace" : "Upload"}
                </label>
                {doc && <button type="button" className="wiz-link" onClick={() => view(doc)}>View</button>}
                {doc && doc.status !== "verified" && <button type="button" className="wiz-link" disabled={Boolean(busy)} onClick={() => { setVerifying(doc.id); setRejecting(null); setChecks({}); }}>Mark verified</button>}
                {doc && doc.status !== "rejected" && <button type="button" className="wiz-link-danger" disabled={Boolean(busy)} onClick={() => { setRejecting(doc.id); setVerifying(null); setNote(""); }}>Reject</button>}
              </div>
              {verifying === doc?.id && (
                <fieldset className="wiz-doc-checks">
                  <legend>Before verifying, check the document</legend>
                  {CHECKS.map((c) => (
                    <label key={c.key} className="wiz-check">
                      <input type="checkbox" checked={checks[c.key] === true} onChange={(e) => setChecks({ ...checks, [c.key]: e.target.checked })} />
                      <span>{c.label}</span>
                    </label>
                  ))}
                  <div className="wiz-doc-reject">
                    <button type="button" className="owner-secondary-button" onClick={() => setVerifying(null)}>Cancel</button>
                    <button type="button" className="owner-secondary-button" disabled={!checksComplete(checks) || Boolean(busy)} onClick={() => review(doc, "verified")}>Verify</button>
                  </div>
                </fieldset>
              )}
              {rejecting === doc?.id && (
                <div className="wiz-doc-reject">
                  <input value={note} maxLength={500} onChange={(e) => setNote(e.target.value)} placeholder="Why? For example, the name doesn't match the business" aria-label="Reason for rejecting" aria-describedby={`reject-hint-${doc.id}`} />
                  <button type="button" className="owner-secondary-button" onClick={() => setRejecting(null)}>Cancel</button>
                  <button type="button" className="owner-secondary-button" disabled={!reasonReady(note) || Boolean(busy)} onClick={() => review(doc, "rejected")}>Reject</button>
                  <p id={`reject-hint-${doc.id}`} className="wiz-hint wiz-doc-reject-hint">10 to 500 characters. The owner sees it.</p>
                </div>
              )}
            </div>
          );
        })}
      </div>
      <p className="wiz-hint">PDF or photo, up to 10 MB. Both required documents must be uploaded before setup can be finished.</p>
    </Section>
  );
}

// ---------------------------------------------------------------------------
// Hours and services (adapts to the industry)
// ---------------------------------------------------------------------------
