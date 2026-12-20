// One business's page, People tab. Moved from BusinessDetails.jsx unchanged (BIZ-30); the page shell passes
// what it worked out from business_detail.
import { useEffect, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { isRoleRaise, onlyActiveOwner, resendAt, roleChangedNotice, roleChoices, roleLabel } from "./people";
import { formatDate, formatDateTime } from "../ownerFormat";
import { Btn, Card, Empty, Note, Pill } from "./shared";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { ActionConfirm } from "../ui/ConfirmPopup";
import ManageMenu from "./ManageMenu";
import { DotText } from "../admin/adminOps";
import { humanize } from "../copy/labels";
import RolePicker from "./RolePicker";
import { Icon } from "../BusinessUI";
import { INVITATIONS_OFF_NOTE, invitationStatusWord } from "../copy/inviteOutcome";
import EmailsOffPopup from "./EmailsOffPopup";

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
    reveal: { title: "Show contact details?", body: "Emails and connection accounts for this business are shown on this page until you leave it. Your reason is recorded first.",
      button: "Show", reason: { min: 10, max: 300 }, run: call("business_contacts_reveal"), onDone: (r) => { setDialog(null); setRevealed(r); } },
    cancel: { title: "Cancel the owner's invitation?", body: "The link stops working and the invited seat is removed, so the same person can be invited again.",
      // the invitation this page shows: the server refuses it if a newer one exists or it changed
      button: "Cancel invitation", danger: true, reason: { min: 10, max: 300 }, run: call("invitation_cancel", { invitationId: owner?.id }), onDone: done("The owner's invitation is canceled.") },
  };
  // R7 (D-115): the new role is chosen in the dialog; the server saves it only from the role this page showed.
  // Raising a role (viewer < staff < manager < admin) needs the check box too (SEC-18); the edge refuses a raise without it.
  const [nextRole, setNextRole] = useState("");
  const [raiseChecked, setRaiseChecked] = useState(false);
  const roleDialog = (m) => ({
    title: `Change ${m.name || "this member"}'s role?`,
    body: `Their role now: ${roleLabel(m.role)}. The new role decides what they can see and do in this business's workspace. Only the business owner can make someone an Admin or change an Admin's role. An owner can only be made or changed through an ownership transfer.`,
    button: "Change role", reason: { min: 10, max: 300 }, needsRole: m,
    // called from the pop-up with the role and check box shown now (see onRun below)
    run: (reason, role, checked) => callOwnerFunction("member_set_role", {
      businessId, userId: m.user_id, role, expected: m.role, reason, raiseChecked: isRoleRaise(m.role, role) ? checked === true : undefined,
    }),
    onDone: async (r) => { setNextRole(""); setRaiseChecked(false); await done(roleChangedNotice(m.name, r?.role))(r); },
  });
  const openRole = (m) => { setNextRole(""); setRaiseChecked(false); setDialog(memberDialog(m, "role")); };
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
  // the row's more_horiz menu: Reset two step sign in, then the destructive Deactivate (never for the only active owner)
  const memberMenu = (m) => [
    ...(m.two_step === true ? [{ key: "mfa", label: "Reset two step sign in", detail: "After the identity check. They set up a new authenticator.",
      run: () => { setChecked(false); setDialog(memberDialog(m, "mfa")); } }] : []),
    ...(["active", "suspended"].includes(m.status) && !onlyActiveOwner(data.members, m) ? [{ key: "status", label: m.status === "active" ? "Deactivate" : "Reactivate",
      detail: m.status === "active" ? "They lose access until they are reactivated." : "They get access again.", danger: m.status === "active",
      run: () => setDialog(memberDialog(m, "status")) }] : []),
  ];
  const d = dialog && (typeof dialog === "string" ? DIALOGS[dialog] : dialog);
  const raising = Boolean(d?.needsRole) && isRoleRaise(d.needsRole.role, nextRole);
  // the page holds it, so a held answer from the server can open it too (D-187)
  const offPopup = emailsOffOpen, setOffPopup = setEmailsOffOpen;
  const muted = (t, title) => <span className="tw:text-sm tw:text-muted-foreground" title={title}>{t}</span>;
  const CHECK = "tw:mt-2 tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-2 tw:text-sm";
  return (
    <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
      {/* D-187: Send again while invitation emails are off. Nothing is sent or changed; owners can go to Switches, the
          switch is never turned on from here (NN-3) */}
      {offPopup && <EmailsOffPopup owner={switchOwner} expires={invitation?.expires_at ? formatDate(invitation.expires_at) : ""} onClose={() => setOffPopup(false)} />}
      {notice && <div className="tw:rounded-[var(--zella-radius-control)] tw:border tw:border-[var(--zella-success-border)] tw:bg-[var(--zella-success-bg)] tw:px-3 tw:py-2 tw:text-sm" role="status">{notice}</div>}
      {!canManage && (
        <p className="tw:m-0 tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="visibility" size="sm" />You can see this business's people. Changing roles, resetting two step sign in and showing contact details need the permission to manage businesses.</p>
      )}
      {d && (
        <ActionConfirm title={d.title} body={d.body} button={d.button} danger={d.danger} reason={d.reason}
          ready={(!d.needsCheck || checked) && (!d.needsRole || (Boolean(nextRole) && (!raising || raiseChecked)))}
          onRun={d.needsRole ? (reason) => d.run(reason, nextRole, raiseChecked) : d.run}
          onDone={d.onDone} onClose={() => { setDialog(null); setChecked(false); setNextRole(""); setRaiseChecked(false); }}>
          {d.needsRole && (
            <RolePicker choices={roleChoices(d.needsRole).map(([v]) => v)} value={nextRole}
              onChange={(v) => { setNextRole(v); setRaiseChecked(false); }} />
          )}
          {raising && (
            <label className={CHECK}><input type="checkbox" checked={raiseChecked} onChange={(e) => setRaiseChecked(e.target.checked)} /> I checked the business owner asked for this.</label>
          )}
          {d.needsCheck && (
            <label className={CHECK}><input type="checkbox" checked={checked} onChange={(e) => setChecked(e.target.checked)} /> I checked who is asking, as the identity check says.</label>
          )}
        </ActionConfirm>
      )}
      <Card title="Members" description={`People with access to this business's workspace.${data.contactsMasked && !revealed ? " Emails are partly hidden." : ""}`}
        action={canManage && data.contactsMasked && (revealed
          ? muted("Contact details shown for this visit. Leaving the page hides them again.")
          : <Btn onClick={() => setDialog("reveal")}><Icon name="visibility" size="sm" />Show contact details</Btn>)}>
        {data.members.length ? (
          <Table>
            <TableHeader><TableRow><TableHead>Name</TableHead><TableHead>Email</TableHead><TableHead>Role</TableHead><TableHead>Status</TableHead><TableHead>Added</TableHead>{signIn && <><TableHead>Last sign in</TableHead><TableHead>Two step</TableHead></>}{canManage && <TableHead aria-label="Actions" />}</TableRow></TableHeader>
            <TableBody>
              {data.members.map((m) => (
                <TableRow key={m.user_id}>
                  <TableCell className="tw:font-medium">{m.name || muted("No name yet")}</TableCell>
                  <TableCell data-label="Email">{emailOf("members", m.user_id, m.email) || muted("Not known")}</TableCell>
                  <TableCell data-label="Role">{roleLabel(m.role)}</TableCell>
                  <TableCell data-label="Status"><DotText tone={m.status === "active" ? "success" : "neutral"}>{humanize(m.status)}</DotText></TableCell>
                  <TableCell data-label="Added">{formatDate(m.created_at)}</TableCell>
                  {signIn && <>
                    <TableCell data-label="Last sign in">{m.last_sign_in_at ? formatDateTime(m.last_sign_in_at) : muted("Never")}</TableCell>
                    <TableCell data-label="Two step">{m.two_step === true ? <DotText tone="success">On</DotText> : m.two_step === false ? <DotText tone="neutral">Off</DotText> : muted("Not known")}</TableCell>
                  </>}
                  {canManage && (
                    // one small action (the everyday one, Change role) plus the more_horiz menu; the destructive action is
                    // last. An owner has no Change role (ownership transfer, D-115); the only active owner has no
                    // Deactivate either (the database refuses it, LAST_OWNER), so it says why. A business has one active
                    // owner (owner, 20 Dec 2026; the database refuses a second, ONE_OWNER_ONLY).
                    <TableCell className="col-actions tw:text-right">
                      <span className="tw:inline-flex tw:items-center tw:justify-end tw:gap-2">
                        {m.role === "admin" && muted("Set by the owner", "Only the business owner can change an Admin's role.")}
                        {roleChoices(m).length > 0 && <Btn onClick={() => openRole(m)}>Change role</Btn>}
                        {onlyActiveOwner(data.members, m) && muted("Only owner", "A business has one active owner. An owner can only be changed through an ownership transfer.")}
                        <ManageMenu icon id={`bd-member-menu-${m.user_id}`} label={`More for ${m.name || "this member"}`} items={memberMenu(m)} />
                      </span>
                    </TableCell>
                  )}
                </TableRow>
              ))}
            </TableBody>
          </Table>
        ) : (
          <Empty icon="group">No members yet. The owner is added when their invitation is sent.</Empty>
        )}
        {canManage && <Note>Show contact details and Reset two step sign in ask for a reason first; the reset also asks you to confirm who is asking. A business has one active owner, changed only by an ownership transfer.</Note>}
      </Card>

      <Card
        title="Invitations"
        description="Sent from setup or by the owner."
        action={
          canManage && invitation && invitation.status !== "accepted" && !isCancelled && (
            <span className="tw:flex tw:flex-wrap tw:gap-2">
              {/* D-168: Send again. D-187: while invitation emails are off it changes nothing and a pop-up says so */}
              <Btn onClick={() => (inviteEmailsLive === false ? setOffPopup(true) : setPending("resend"))} disabled={busy || Boolean(retryAt)}
                title={retryAt ? `Can be sent again at ${formatDateTime(retryAt)}` : undefined}>
                Send again
              </Btn>
              <Btn variant="ghost" className="tw:text-destructive" onClick={() => setDialog("cancel")} disabled={busy}>Cancel invitation</Btn>
            </span>
          )
        }
      >
        {/* owner review M2 on #704: the card says the switch is off, next to the invitations it is about (UX-1) */}
        {inviteEmailsLive === false && (
          <div className="tw:mb-3 tw:flex tw:items-start tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-[var(--zella-alt)] tw:px-3 tw:py-2 tw:text-sm" role="status"><Icon name="info" size="sm" /><div><strong>{OFF_LEAD}</strong> {OFF_REST}</div></div>
        )}
        {retryAt && canManage && <p className="tw:m-0 tw:mb-3 tw:text-sm tw:text-muted-foreground">An invitation went out a few minutes ago. It can be sent again at {formatDateTime(retryAt)}.</p>}
        {data.invitations.length ? (
          <Table>
            <TableHeader><TableRow><TableHead>Name</TableHead><TableHead>Email</TableHead><TableHead>Role</TableHead><TableHead>Status</TableHead><TableHead>Invited</TableHead><TableHead>Expires</TableHead><TableHead>Last error</TableHead></TableRow></TableHeader>
            <TableBody>
              {data.invitations.map((i) => (
                <TableRow key={i.id}>
                  <TableCell>{i.owner_name}</TableCell>
                  <TableCell>{emailOf("invitations", i.id, i.email)}</TableCell>
                  <TableCell>{i.role === "owner" || !i.role ? "Owner" : i.role[0].toUpperCase() + i.role.slice(1)}</TableCell>
                  <TableCell>
                    <Pill tone={i.status === "accepted" ? "success" : i.status === "failed" || i.status === "expired" ? "danger" : "neutral"}>
                      {invitationStatusWord(i.status)}
                    </Pill>
                  </TableCell>
                  <TableCell>{formatDateTime(i.invited_at)}</TableCell>
                  <TableCell>{formatDate(i.expires_at)}</TableCell>
                  <TableCell className="tw:text-muted-foreground">{i.last_error ? "Didn't go through. Use Send again to try again." : "No problems"}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        ) : (
          <Empty icon="mail">No invitations yet.</Empty>
        )}
      </Card>
    </div>
  );
}
