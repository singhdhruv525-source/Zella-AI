// One business's page, People tab, in the kit's layout (owner-approved mock-ups KitBusinessTabs2.jsx and
// KitBusinessSetupTabs.jsx): Members and Invitations as kit tables, with the same dialogs, permission gates and words as
// before. Emails arrive masked from the server and are shown as sent; only the audited "Show contact details" answer
// (business_contacts_reveal, for this visit) shows them in full. Before live a strip lists the server's open owner checks,
// and an empty Members card names the one step that adds the owner.
import { useEffect, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { isRoleRaise, onlyActiveOwner, resendAt, roleChangedNotice, roleChoices, roleLabel } from "./people";
import { formatDate, formatDateTime } from "../ownerFormat";
import { ActionConfirm } from "../ui/ConfirmPopup";
import { humanize } from "../copy/labels";
import RolePicker from "./RolePicker";
import { INVITATIONS_OFF_NOTE, invitationStatusWord } from "../copy/inviteOutcome";
import EmailsOffPopup from "./EmailsOffPopup";
import { Button } from "@/components/ui/button";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { initials } from "./vitals.js";
import { Details, EmptyBlock, Notice, RowMenu, Section } from "./kit";
import { Icon } from "@/Icon";
import { SHOWN_MEMBERS, invitationGroups, lastSeen, ownerInviteState, wentLive } from "./sectionKit.js";

// inviteEmailsLive: the invitation emails switch as the page read it (true, false, or null when unknown; R6, D-145)
// the lead phrase in bold, the rest in body text
const [OFF_LEAD, OFF_REST] = INVITATIONS_OFF_NOTE.split(/(?<=\.) /);

// switchOwner: the signed in admin is a Zella Voice owner, who can ask to turn the switch on (live_switches' approver)
export default function PeopleTab({ data, b, invitation, isCancelled, canManage, busy, setPending, businessId, load, inviteEmailsLive = null, switchOwner = false,
  emailsOffOpen = false, setEmailsOffOpen = () => {}, onOpenSetup }) {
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
  // the row's menu (owner-approved density, 13 Dec 2026): the everyday action first, then why something isn't offered,
  // the destructive action last, and when they were added
  const memberMenu = (m) => [
    ...(roleChoices(m).length > 0 ? [{ key: "role", label: "Change role", detail: "Choose what they can see and do. A raise asks for a second check.", run: () => openRole(m) }] : []),
    ...(m.role === "admin" ? [{ key: "admin", label: "Set by the owner", detail: "Only the business owner can change an Admin's role.", disabled: true }] : []),
    ...(m.two_step === true ? [{ key: "mfa", label: "Reset two step sign in", detail: "After the identity check. They set up a new authenticator.",
      run: () => { setChecked(false); setDialog(memberDialog(m, "mfa")); } }] : []),
    ...(["active", "suspended"].includes(m.status) && !onlyActiveOwner(data.members, m) ? [{ key: "status", label: m.status === "active" ? "Deactivate" : "Reactivate",
      detail: m.status === "active" ? "They lose access until they are reactivated." : "They get access again.", danger: m.status === "active",
      run: () => setDialog(memberDialog(m, "status")) }] : []),
    ...(onlyActiveOwner(data.members, m) ? [{ key: "only", label: "Only owner", detail: "A business always keeps one active owner. An owner can only be changed through an ownership transfer.", disabled: true }] : []),
    { key: "added", label: `Added ${formatDate(m.created_at)}`, disabled: true },
  ];
  const d = dialog && (typeof dialog === "string" ? DIALOGS[dialog] : dialog);
  const raising = Boolean(d?.needsRole) && isRoleRaise(d.needsRole.role, nextRole);
  // the page holds it, so a held answer from the server can open it too (D-187)
  const offPopup = emailsOffOpen, setOffPopup = setEmailsOffOpen;
  const members = data.members ?? [];
  // a suspended member has no access until reactivated, so the heading never counts them as having it
  const suspendedN = members.filter((m) => m.status === "suspended").length;
  // the read sends at most SHOWN_MEMBERS: past it the suspended count is a lower bound
  const suspendedText = members.length >= SHOWN_MEMBERS ? `${suspendedN} or more suspended` : `${suspendedN} suspended`;
  const invitations = data.invitations ?? [];
  // before live with no owner: the one step that adds one (setup resumes in order until it is finished)
  // the owner is invited from the setup's owner step (only the business owner invites staff); outline, as the header's
  // Continue setup is the page's one primary action before live (UX-7)
  // a suspended business can't continue setup until it is reactivated (the page says so)
  const addOwner = !invitation && canManage && !isCancelled && !b?.suspended_at
    ? <Button type="button" variant="outline" onClick={() => onOpenSetup(b.id, "owner")}><Icon name="person_add" size="sm" />Invite the owner</Button>
    : null;
  const tz = b?.timezone ?? "America/New_York";
  // open invitations (failed and expired ones too, so they can be sent again), but only those on their way count as
  // waiting; canceled ones are listed with the closed ones (sectionKit.js invitationGroups, CodeAnt on #816)
  const { open: waiting, description: inviteWords, accepted, revoked } = invitationGroups(data.invitations ?? [], Date.now());
  // the owner's invitation as the empty state says it: a failed or expired one is never "was invited" (CodeAnt on #816)
  const ownerInvite = ownerInviteState(invitation, Date.now());
  const canResend = canManage && invitation && invitation.status !== "accepted" && !isCancelled;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {/* D-187: Send again while invitation emails are off. Nothing is sent or changed; owners can go to Switches, the
          switch is never turned on from here (NN-3) */}
      {offPopup && <EmailsOffPopup owner={switchOwner} expires={invitation?.expires_at ? formatDate(invitation.expires_at) : ""} onClose={() => setOffPopup(false)} />}
      {notice && <Notice tone="success">{notice}</Notice>}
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
            <label className="bd-check"><input type="checkbox" checked={raiseChecked} onChange={(e) => setRaiseChecked(e.target.checked)} /> I checked the business owner asked for this.</label>
          )}
          {d.needsCheck && (
            <label className="bd-check"><input type="checkbox" checked={checked} onChange={(e) => setChecked(e.target.checked)} /> I checked who is asking, as the identity check says.</label>
          )}
        </ActionConfirm>
      )}
      <Section flush title="Members"
        description={members.length
          ? `${members.length >= SHOWN_MEMBERS ? `${SHOWN_MEMBERS} or more people` : `${members.length} ${members.length === 1 ? "person" : "people"}`} ${suspendedN ? `in this business's workspace, ${suspendedText}` : "with access to this business's workspace"}.${data.contactsMasked && !revealed ? " Emails are partly hidden." : ""}`
          : "No one has joined yet."}
        action={canManage && data.contactsMasked && (members.length > 0 || invitations.length > 0) && (revealed
          ? <span className="tw:text-sm tw:text-muted-foreground">Contact details shown for this visit. Leaving the page hides them again.</span>
          : <Button type="button" variant="outline" size="sm" onClick={() => setDialog("reveal")}>Show contact details</Button>)}>
        {members.length ? (
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead className="tw:ps-6">Name</TableHead>
                <TableHead>Role</TableHead>
                <TableHead className="tw:hidden tw:md:table-cell">Status</TableHead>
                {signIn && <><TableHead className="tw:hidden tw:lg:table-cell">Last sign in</TableHead><TableHead className="tw:hidden tw:lg:table-cell">Two step sign in</TableHead></>}
                {canManage && <TableHead className="tw:pe-6"><span className="tw:sr-only">Actions</span></TableHead>}
              </TableRow>
            </TableHeader>
            <TableBody>
              {members.map((m) => (
                <TableRow key={m.user_id}>
                  <TableCell className="tw:ps-6 tw:py-3">
                    <div className="tw:flex tw:items-center tw:gap-3">
                      <span className="tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:border tw:text-xs tw:text-muted-foreground" aria-hidden="true">{initials(m.name || "?")}</span>
                      <div className="tw:min-w-0">
                        <div className="tw:font-medium">{m.name || <span className="tw:text-muted-foreground">No name yet</span>}</div>
                        <div className="tw:text-sm tw:text-muted-foreground tw:whitespace-normal tw:break-all">{emailOf("members", m.user_id, m.email) || "Email not known"}</div>
                        {/* on a phone the status folds under the email, still as a word (UX-21) */}
                        <div className="tw:mt-1 tw:md:hidden"><StatusBadge tone={m.status === "active" ? "success" : "neutral"}>{humanize(m.status) || "Not known"}</StatusBadge></div>
                      </div>
                    </div>
                  </TableCell>
                  <TableCell>{roleLabel(m.role)}</TableCell>
                  <TableCell className="tw:hidden tw:md:table-cell"><StatusBadge tone={m.status === "active" ? "success" : "neutral"}>{humanize(m.status) || "Not known"}</StatusBadge></TableCell>
                  {signIn && <>
                    <TableCell className="tw:hidden tw:lg:table-cell tw:text-muted-foreground">{m.last_sign_in_at ? <time dateTime={m.last_sign_in_at} title={formatDateTime(m.last_sign_in_at)}>{lastSeen(m.last_sign_in_at, tz)}</time> : "Never"}</TableCell>
                    <TableCell className="tw:hidden tw:lg:table-cell">{m.two_step === true ? <StatusBadge tone="success">On</StatusBadge> : m.two_step === false ? <StatusBadge tone="warning">Off</StatusBadge> : <span className="tw:text-muted-foreground">Not known</span>}</TableCell>
                  </>}
                  {canManage && (
                    // one small action (the everyday one, Change role) plus the row's more menu; the destructive action is
                    // last. An owner has no Change role (ownership transfer, D-115); the only active owner has no
                    // Deactivate either (the database refuses it, LAST_OWNER), so it says why.
                    <TableCell className="tw:pe-6 tw:text-end">
                      <RowMenu label={`More for ${m.name || "this member"}`} items={memberMenu(m)} />
                    </TableCell>
                  )}
                </TableRow>
              ))}
            </TableBody>
          </Table>
        ) : wentLive(b) ? (
          <EmptyBlock icon="group" title="No members yet">The owner is added when their invitation is sent.</EmptyBlock>
        ) : (
          <EmptyBlock icon="person_add" action={addOwner}
            title={ownerInvite === "failed" ? "The owner's invitation didn't go through" : ownerInvite === "expired" ? "The owner's invitation expired"
              : ownerInvite === "waiting" ? "The owner hasn't joined yet" : "No owner yet"}>
            {ownerInvite === "failed" || ownerInvite === "expired"
              ? "The owner hasn't been able to join. Send the invitation again under Invitations."
              : ownerInvite === "waiting" ? "The owner was invited. They show here once they accept, and can then invite their team."
                : "Every business needs an owner before it goes live. The owner gets an email to join and can then invite their team."}
          </EmptyBlock>
        )}
      </Section>

      <Section flush={waiting.length > 0} title="Invitations"
        description={inviteWords}>
        {(invitations.length > 0 && inviteEmailsLive === false) || (retryAt && canManage) ? (
          <div className="tw:flex tw:flex-col tw:gap-1 tw:px-6 tw:pb-3 tw:text-sm">
            {/* owner review M2 on #704: the card says the switch is off, next to the invitations it is about (UX-1) */}
            {invitations.length > 0 && inviteEmailsLive === false && <p role="status" className="tw:m-0 tw:text-muted-foreground"><strong className="tw:text-foreground">{OFF_LEAD}</strong> {OFF_REST}</p>}
            {retryAt && canManage && <p className="tw:m-0 tw:text-muted-foreground">An invitation went out a few minutes ago. It can be sent again at {formatDateTime(retryAt)}.</p>}
          </div>
        ) : null}
        {waiting.length > 0 && (
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:border-t tw:p-0" aria-label="Open invitations">
            {waiting.map((i) => (
              <li key={i.id} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:px-6 tw:py-3 tw:text-sm">
                <span className="tw:min-w-0 tw:flex-[1_1_220px]">
                  <span className="tw:block tw:font-medium tw:break-words">{emailOf("invitations", i.id, i.email) || i.owner_name || "Email not known"}</span>
                  <span className="tw:block tw:text-muted-foreground">
                    {i.role === "owner" || !i.role ? "Owner" : i.role[0].toUpperCase() + i.role.slice(1)}, sent {formatDate(i.invited_at)}{i.expires_at ? `, expires ${formatDate(i.expires_at)}` : ""}
                  </span>
                  {i.last_error && <span className="tw:block tw:text-[var(--zella-danger)]">Didn't go through. Use Send again to try again.</span>}
                </span>
                <StatusBadge tone={i.status === "failed" || i.status === "expired" ? "danger" : "warning"}>{invitationStatusWord(i.status)}</StatusBadge>
                {i.id === invitation?.id && canResend && (
                  <span className="tw:flex tw:flex-wrap tw:gap-2">
                    {/* D-168: Send again. D-187: while invitation emails are off it changes nothing and a pop-up says so */}
                    <Button type="button" variant="outline" size="sm" onClick={() => (inviteEmailsLive === false ? setOffPopup(true) : setPending("resend"))} disabled={busy || Boolean(retryAt)}
                      title={retryAt ? `Can be sent again at ${formatDateTime(retryAt)}` : undefined}>Send again</Button>
                    <Button type="button" variant="ghost" size="sm" className="tw:text-[var(--zella-danger)]" onClick={() => setDialog("cancel")} disabled={busy}>Cancel invitation</Button>
                  </span>
                )}
              </li>
            ))}
          </ul>
        )}
      </Section>
      {accepted.length > 0 && (
        <Details title={`Accepted invitations (${accepted.length})`} note="They are members now">
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0 tw:text-sm">
            {accepted.map((i) => (
              <li key={i.id}><span className="tw:font-medium">{emailOf("invitations", i.id, i.email) || i.owner_name || "Email not known"}</span>
                <span className="tw:text-muted-foreground">, {i.role === "owner" || !i.role ? "Owner" : i.role[0].toUpperCase() + i.role.slice(1)}, sent {formatDate(i.invited_at)}</span></li>
            ))}
          </ul>
        </Details>
      )}
      {revoked.length > 0 && (
        <Details title={`Canceled invitations (${revoked.length})`} note="Canceled before they were accepted">
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0 tw:text-sm">
            {revoked.map((i) => (
              <li key={i.id}><span className="tw:font-medium">{emailOf("invitations", i.id, i.email) || i.owner_name || "Email not known"}</span>
                <span className="tw:text-muted-foreground">, {i.role === "owner" || !i.role ? "Owner" : i.role[0].toUpperCase() + i.role.slice(1)}, sent {formatDate(i.invited_at)}</span></li>
            ))}
          </ul>
        </Details>
      )}
    </div>
  );
}
