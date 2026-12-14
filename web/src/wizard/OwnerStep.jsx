// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { EmailField } from "../formFields";
import { useState } from "react";
import { supabase } from "../supabase";
import { Icon } from "../BusinessUI";
import { DOCUMENT_MAX_BYTES, DOCUMENT_TYPES } from "../onboardingConfig";
import { callOwnerFunction } from "./api";
import { KitField as Field } from "./kitField";
import { DOC_ROWS, docRowStatus } from "./ownerDocs.js";
import { UsPhone } from "./UsPhone.jsx";
import { CHECKS, checksComplete, decideError, listOutdated } from "../admin/verification.js";
import { reasonReady, reviewRequest } from "./documentReview";
import { Input } from "@/components/ui/input";
import { Button, buttonVariants } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";

// The invitation's stored status, in words people read
const INVITATION_WORDS = { pending: "Not sent yet", sent: "Sent", accepted: "Accepted", failed: "Not sent", revoked: "Canceled", cancelled: "Canceled", expired: "Expired" };

export function OwnerStep({ value, onChange, invitation, showErrors }) {
  const set = (key) => (event) => onChange({ ...value, [key]: event.target.value });
  const sent = invitation && ["sent", "accepted"].includes(invitation.status);

  const inviteTone = invitation?.status === "failed" ? "danger" : sent ? "success" : "neutral";

  // the approved mock-up (14 Dec 2026, /dev/mockups/create-owner): label-left rows from the kit, no asterisks; the
  // step's own heading names it (Owner and verification)
  return (
    <div className="owner-form-grid">
      <Field label="Owner full name" hint="As on their photo ID">
        <Input value={value.name} onChange={set("name")} placeholder="Daniel Rivera"
          aria-invalid={showErrors && !value.name.trim()} aria-describedby={showErrors && !value.name.trim() ? "wiz-error" : undefined} />
      </Field>
      <Field label="Owner email" bare hint={sent ? "Already invited, so the email can't be changed here." : "They sign in with this; the invitation goes here"}>
        <EmailField label="Owner email" value={value.email} onChange={(email) => onChange({ ...value, email })} placeholder="owner@example.com" disabled={sent} required showErrors={showErrors} />
      </Field>
      <Field label="Owner phone" hint="Optional. For urgent alerts" bare>
        <UsPhone label="Owner phone" placeholder="(555) 555-0141" keepSaved value={value.phone} onChange={(phone) => onChange({ ...value, phone })} showErrors={showErrors} />
      </Field>
      <Field label="Invitation" hint={sent ? "Sent to the owner's email" : "Sent when you finish setup on the Review step, not now"} bare>
        <div className="tw:flex tw:min-h-11 tw:flex-wrap tw:items-center tw:gap-2">
          <StatusBadge tone={inviteTone}>{INVITATION_WORDS[invitation?.status ?? "pending"] ?? "Status unknown"}</StatusBadge>
          {invitation?.last_error && <span className="tw:text-sm tw:text-muted-foreground">The last invitation didn't go through. Finishing setup sends it again.</span>}
        </div>
      </Field>
    </div>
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
      <div className="owner-form-grid">
        <Field label="Owner's photo ID" hint="Required before the business goes live. The owner verifies it after the invitation." bare>
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" title="Needs sql/zella_onboarding.sql">Document storage isn't switched on yet, so nothing can be uploaded here. Setup can be finished without it.</p>
        </Field>
      </div>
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

  // one row per document (approved mock-up), the photo ID first: where it stands in words and one upload button;
  // View, Mark verified and Reject once a file is there (the Verification desk's rules: admin/verification.js)
  return (
    <div className="owner-form-grid wiz-docs-rows">
      {problem && <div className="owner-form-error" role="alert">{problem}</div>}
      {DOC_ROWS.map((k) => {
        const doc = byKind[k.kind];
        const [tone, words] = docRowStatus(k, doc);
        return (
          <Field key={k.kind} label={k.label} hint={k.hint} bare>
            <div className="tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:p-3">
              <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
                <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-1">
                  <StatusBadge tone={tone} className="tw:self-start">{words}</StatusBadge>
                  {doc && <span className="tw:truncate tw:text-sm tw:text-muted-foreground">{doc.file_name}, {Math.max(1, Math.round(doc.size_bytes / 1024))} KB</span>}
                  {doc?.status === "rejected" && doc.review_note && <span className="tw:text-sm tw:text-destructive">Rejected: {doc.review_note}</span>}
                </div>
                <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                  {doc && <Button type="button" variant="ghost" onClick={() => view(doc)}>View</Button>}
                  {doc && doc.status !== "verified" && <Button type="button" variant="ghost" disabled={Boolean(busy)} onClick={() => { setVerifying(doc.id); setRejecting(null); setChecks({}); }}>Mark verified</Button>}
                  {doc && doc.status !== "rejected" && <Button type="button" variant="ghost" className="tw:text-destructive" disabled={Boolean(busy)} onClick={() => { setRejecting(doc.id); setVerifying(null); setNote(""); }}>Reject</Button>}
                  <label className={`${buttonVariants({ variant: "outline" })} wiz-upload${busy === k.kind ? " busy" : ""}`}>
                    <input type="file" className="tw:sr-only" accept={DOCUMENT_TYPES.join(",")} disabled={Boolean(busy)} onChange={(e) => { upload(k.kind, e.target.files?.[0]); e.target.value = ""; }} />
                    <Icon name="upload" size="sm" />{busy === k.kind ? "Uploading…" : doc ? "Replace" : k.upload}
                  </label>
                </div>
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
                    <Button type="button" variant="outline" onClick={() => setVerifying(null)}>Cancel</Button>
                    <Button type="button" disabled={!checksComplete(checks) || Boolean(busy)} onClick={() => review(doc, "verified")}>Verify</Button>
                  </div>
                </fieldset>
              )}
              {rejecting === doc?.id && (
                <div className="wiz-doc-reject">
                  <Input value={note} maxLength={500} onChange={(e) => setNote(e.target.value)} placeholder="Why? For example, the name doesn't match the business" aria-label="Reason for rejecting" aria-describedby={`reject-hint-${doc.id}`} />
                  <Button type="button" variant="outline" onClick={() => setRejecting(null)}>Cancel</Button>
                  <Button type="button" variant="destructive" disabled={!reasonReady(note) || Boolean(busy)} onClick={() => review(doc, "rejected")}>Reject</Button>
                  <p id={`reject-hint-${doc.id}`} className="wiz-hint wiz-doc-reject-hint">10 to 500 characters. The owner sees it.</p>
                </div>
              )}
            </div>
          </Field>
        );
      })}
      <p className="wiz-hint">PDF or photo, up to 10 MB. None is needed to finish setup: the owner verifies their photo ID after the invitation. Files are private: only Zella Voice admins can open them, through a link that expires after a minute.</p>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Hours and services (adapts to the industry)
// ---------------------------------------------------------------------------
