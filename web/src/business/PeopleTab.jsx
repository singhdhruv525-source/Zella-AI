// One business's page, People tab. Moved from BusinessDetails.jsx unchanged (BIZ-30); the page shell passes
// what it worked out from business_detail.
import { useEffect, useRef, useState } from "react";
import { Pill } from "../OwnerOverview";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { resendAt, roleChoices, roleLabel } from "./people";
import { formatDate, formatDateTime } from "../ownerFormat";
import { Card, Empty } from "./shared";
import { ActionConfirm } from "../ui/ConfirmPopup";
import { Icon } from "../BusinessUI";
import { INVITATIONS_OFF_NOTE, emailsOffPopup, invitationStatusWord } from "../copy/inviteOutcome";
import { CloseButton, Popup } from "../ui/Popup";
import { navigate } from "../router";
import { keepBrand } from "../ui/popupLogic";

// inviteEmailsLive: the invitation emails switch as the page read it (true, false, or null when unknown; R6, D-145)
// the lead phrase in the tone colour, the rest in body text (DESIGN_SYSTEM banners)
const [OFF_LEAD, OFF_REST] = INVITATIONS_OFF_NOTE.split(/(?<=\.) /);

// switchOwner: the signed in admin is a Zella Voice owner, who can ask to turn the switch on (live_switches' approver)
export default function PeopleTab({ data, invitation, isCancelled, canManage, busy, setPending, businessId, load, inviteEmailsLive = null, switchOwner = false,
  emailsOffOpen = false, setEmailsOffOpen = () => {} }) {
  // UI-06: last sign in and two step status, sent only to admins with businesses.manage
  const signIn = data.signInFactsAllowed === true;
  const [dialog, setDialog] = useState(null);
  const [revealed, setRevealed] = useState(null);   // BIZ-22: for this response only, never kept
  const [notice, setNotice] = useState("");
  const call = (action, extra) => (reason) => callOwnerFunction(action, { businessId, reason, ...extra });
  const done = (text) => async (r) => { setDialog(null); setNotice(text + (r?.auditWarning ? ` ${r.auditWarning}` : "")); await load(); };
  const owner = (data.invitations ?? []).find((i) => (i.role ?? "owner") === "owner" && i.id === invitation?.id) ?? invitation;
  // the Resend button comes back on its own when the cooldown ends (a timer to that moment, cleared on change)
  const [, setTick] = useState(0);
  const retryAt = resendAt(owner?.invited_at, new Date());
  const retryMs = retryAt ? retryAt.getTime() : null;
  useEffect(() => {
    if (!retryMs) return undefined;
    const t = setTimeout(() => setTick((n) => n + 1), Math.max(0, retryMs - Date.now()) + 250);
    return () => clearTimeout(t);
  }, [retryMs]);
  const emailOf = (kind, id, masked) => revealed?.[kind]?.find((x) => (x.user_id ?? x.id) === id)?.email ?? masked;
  const DIALOGS = {
    reveal: { title: "Show contact details?", body: "Emails, callers' numbers and connection accounts for this business are shown on this page until you leave it. Your reason is recorded first.",
      button: "Show", reason: { min: 10, max: 300 }, run: call("business_contacts_reveal"), onDone: (r) => { setDialog(null); setRevealed(r); } },
    cancel: { title: "Cancel the owner's invitation?", body: "The link stops working and the invited seat is removed, so the same person can be invited again.",
      // the invitation this page shows: the server refuses it if a newer one exists or it changed
      button: "Cancel invitation", danger: true, reason: { min: 10, max: 300 }, run: call("invitation_cancel", { invitationId: owner?.id }), onDone: done("The owner's invitation is canceled.") },
  };
  // R7 (D-115): the new role is chosen in the dialog; the server saves it only from the role this page showed
  const [nextRole, setNextRole] = useState("");
  const roleDialog = (m) => ({
    title: `Change ${m.name || "this member"}'s role?`,
    body: `They are ${roleLabel(m.role)} now. The new role decides what they can see and do in this business's workspace. Owners change only through an ownership transfer.`,
    button: "Change role", reason: { min: 10, max: 300 }, needsRole: m,
    run: (reason) => callOwnerFunction("member_set_role", { businessId, userId: m.user_id, role: nextRoleRef.current, expected: m.role, reason }),
    onDone: async (r) => { setNextRole(""); await done(`Role changed to ${roleLabel(r?.role)}.`)(r); },
  });
  const nextRoleRef = useRef("");
  nextRoleRef.current = nextRole;
  const memberDialog = (m, kind) => kind === "role" ? roleDialog(m) : kind === "status"
    ? { title: m.status === "active" ? "Deactivate this member?" : "Reactivate this member?",
        body: m.status === "active" ? "They lose access to this business's workspace until they are reactivated." : "They get access to this business's workspace again.",
        button: m.status === "active" ? "Deactivate" : "Reactivate", danger: m.status === "active", reason: { min: 10, max: 300 },
        // from the status this page showed and when it was read: the server refuses a change made from a stale page
        run: call("member_set_status", { userId: m.user_id, status: m.status === "active" ? "suspended" : "active", expected: m.status, seenAt: data.readAt }), onDone: done("Member access updated.") }
    : { title: "Reset this member's two step sign in?", body: "Their authenticator is removed and they set a new one up at their next sign in. Do this only after the identity check (call back the business's number on record).",
        button: "Reset two step sign in", danger: true, reason: { min: 10, max: 300 }, needsCheck: true,
        run: (reason) => callOwnerFunction("member_mfa_reset", { businessId, userId: m.user_id, reason, identityChecked: true }),
        onDone: async (r) => { setChecked(false); await done("Two step sign in reset.")(r); } };
  const [checked, setChecked] = useState(false);
  const d = dialog && (typeof dialog === "string" ? DIALOGS[dialog] : dialog);
  // the page holds it, so a held answer from the server can open it too (D-187)
  const offPopup = emailsOffOpen, setOffPopup = setEmailsOffOpen;
  const off = offPopup && emailsOffPopup(switchOwner ? "owner" : "admin", invitation?.expires_at ? formatDate(invitation.expires_at) : "");
  return (
    <div className="op-stack">
      {/* D-187: Send again while invitation emails are off. Nothing is sent or changed; owners can go to Switches, the
          switch is never turned on from here (NN-3) */}
      {off && (
        <Popup size="dialog" tint="calm" icon="info" title={off.title} onClose={() => setOffPopup(false)}
          footer={<>
            <CloseButton>{off.close}</CloseButton>
            <span className="zp-sp" />
            {off.open && <button type="button" className="zp-btn" onClick={() => { setOffPopup(false); navigate("/ai-phone/switches"); }}>{off.open}</button>}
          </>}>
          <p className="zp-p">{keepBrand(off.body)}</p>
        </Popup>
      )}
      {notice && <div className="ic-notice" role="status">{notice}</div>}
      {canManage && data.contactsMasked && (
        <div className="bd-reveal">
          {revealed ? <span className="op-muted">Contact details shown for this visit. Leaving the page hides them again.</span>
            : <button type="button" className="owner-secondary-button op-small" onClick={() => setDialog("reveal")}>Show contact details</button>}
        </div>
      )}
      {d && (
        <ActionConfirm title={d.title} body={d.body} button={d.button} danger={d.danger} reason={d.reason} ready={(!d.needsCheck || checked) && (!d.needsRole || Boolean(nextRole))}
          onRun={d.run} onDone={d.onDone} onClose={() => { setDialog(null); setChecked(false); setNextRole(""); }}>
          {d.needsRole && (
            <label className="owner-field">
              <span>New role</span>
              <select value={nextRole} onChange={(e) => setNextRole(e.target.value)}>
                <option value="">Choose a role</option>
                {roleChoices(d.needsRole).map(([v, l]) => <option key={v} value={v}>{l}</option>)}
              </select>
            </label>
          )}
          {d.needsCheck && (
            <label className="bd-check"><input type="checkbox" checked={checked} onChange={(e) => setChecked(e.target.checked)} /> I checked who is asking, as the identity check says</label>
          )}
        </ActionConfirm>
      )}
      <Card title="Members" description="People with access to this business's workspace.">
        {data.members.length ? (
          <div className="owner-table-wrap" tabIndex={0}>
            <table className="owner-table">
              <thead><tr><th>Name</th><th>Email</th><th>Role</th><th>Status</th><th>Added</th>{signIn && <><th>Last sign in</th><th>Two step</th></>}{canManage && <th aria-label="Actions" />}</tr></thead>
              <tbody>
                {data.members.map((m) => (
                  <tr key={m.user_id}>
                    <td>{m.name || <span className="op-muted">No name yet</span>}</td>
                    <td>{emailOf("members", m.user_id, m.email) || <span className="op-muted">Not known</span>}</td>
                    <td className="op-cap">{m.role}</td>
                    <td><Pill tone={m.status === "active" ? "success" : "neutral"}>{m.status}</Pill></td>
                    <td>{formatDate(m.created_at)}</td>
                    {signIn && <>
                      <td>{m.last_sign_in_at ? formatDateTime(m.last_sign_in_at) : <span className="op-muted">Never</span>}</td>
                      <td>{m.two_step === true ? <Pill tone="success">On</Pill> : m.two_step === false ? <Pill tone="neutral">Off</Pill> : <span className="op-muted">Not known</span>}</td>
                    </>}
                    {canManage && (
                      <td className="bd-row-actions">
                        {["active", "suspended"].includes(m.status) && (
                          <button type="button" className="owner-secondary-button op-small" onClick={() => setDialog(memberDialog(m, "status"))}>{m.status === "active" ? "Deactivate" : "Reactivate"}</button>
                        )}
                        {roleChoices(m).length > 0 && <button type="button" className="owner-secondary-button op-small" onClick={() => { setNextRole(""); setDialog(memberDialog(m, "role")); }}>Change role</button>}
                        {m.two_step === true && <button type="button" className="owner-secondary-button op-small" onClick={() => { setChecked(false); setDialog(memberDialog(m, "mfa")); }}>Reset two step sign in</button>}
                      </td>
                    )}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <Empty>No members yet. The owner is added when their invitation is sent.</Empty>
        )}
      </Card>

      <Card
        title="Invitations"
        action={
          canManage && invitation && invitation.status !== "accepted" && !isCancelled && (
            <div className="bd-row-actions">
              {/* D-168: Send again. D-187: while invitation emails are off it changes nothing and a pop-up says so */}
              <button type="button" className="owner-secondary-button op-small" onClick={() => (inviteEmailsLive === false ? setOffPopup(true) : setPending("resend"))} disabled={busy || Boolean(retryAt)}
                title={retryAt ? `Can be sent again at ${formatDateTime(retryAt)}` : undefined}>
                Send again
              </button>
              <button type="button" className="wiz-link-danger" onClick={() => setDialog("cancel")} disabled={busy}>Cancel invitation</button>
            </div>
          )
        }
      >
        {/* owner review M2 on #704: the card says the switch is off, next to the invitations it is about (UX-1) */}
        {inviteEmailsLive === false && (
          <div className="banner-info" role="status"><Icon name="info" /><div><strong>{OFF_LEAD}</strong> {OFF_REST}</div></div>
        )}
        {retryAt && canManage && <p className="op-muted bd-hint">An invitation went out a few minutes ago. It can be sent again at {formatDateTime(retryAt)}.</p>}
        {data.invitations.length ? (
          <div className="owner-table-wrap" tabIndex={0}>
            <table className="owner-table">
              <thead><tr><th>Name</th><th>Email</th><th>Role</th><th>Status</th><th>Invited</th><th>Expires</th><th>Last error</th></tr></thead>
              <tbody>
                {data.invitations.map((i) => (
                  <tr key={i.id}>
                    <td>{i.owner_name}</td>
                    <td>{emailOf("invitations", i.id, i.email)}</td>
                    <td>{i.role === "owner" || !i.role ? "Owner" : i.role[0].toUpperCase() + i.role.slice(1)}</td>
                    <td>
                      <Pill tone={i.status === "accepted" ? "success" : i.status === "failed" || i.status === "expired" ? "danger" : "neutral"}>
                        {invitationStatusWord(i.status)}
                      </Pill>
                    </td>
                    <td>{formatDateTime(i.invited_at)}</td>
                    <td>{formatDate(i.expires_at)}</td>
                    <td className="op-muted">{i.last_error ? "Didn't go through. Use Send again to try again." : "No problems"}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <Empty>No invitations yet.</Empty>
        )}
      </Card>
    </div>
  );
}
