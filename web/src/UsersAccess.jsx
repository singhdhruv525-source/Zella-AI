import { useCallback, useEffect, useState } from "react";
import "./OwnerPages.css";
import "./UsersAccess.css";
import { Icon } from "./BusinessUI";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { EmailField } from "./formFields";
import { checkEmail } from "./formValidation";
import { Pill } from "./OwnerOverview";
import { formatDate, timeAgo } from "./ownerFormat";
import { friendlyError } from "./admin/adminOps";
import { SIGNED_OUT_EVERYWHERE, needsFreshCode, signedOutText } from "./adminAccess";
import { verifyMfaCode } from "./mfa";
import SecurityRefusals from "./settings/panels/SecurityRefusals";
import { RESTRICTED, ROLE_LABELS, ownerChangeChoices } from "./copy/adminRoles";
import AccessRequests from "./admin/AccessRequests";
import { GuardConfirm } from "./ui/ConfirmPopup";
import { isPlatformOwner } from "./lib/platformOwner.js";
import RolesAccess from "./admin/RolesAccess.jsx";

// What each restricted role can do is set below the list, in What each admin role can do (admin/RolesAccess.jsx).
// C2: a new admin starts read only, so it comes first; Super admin last, and it needs a reason. The owner role is never
// chosen here: it is asked for on an existing admin and a second person approves it (R1).
const INVITE_ROLES = ["read_only_admin", ...RESTRICTED.filter((r) => r !== "read_only_admin"), "super_admin"];
// Approving admins are retired (AA1): only the owner and the owner's partner approve, so an invite never asks for one.
const NEW_INVITE = { email: "", role: "read_only_admin", reason: "" };

// What a role may do, in words, from the server's own role definitions (roles_get: the permission catalog and each
// restricted role's permissions). The owner and super admin rules match the server's check in owner-provision-business.
function roleExplanation(role, roles) {
  if (role === "zella_owner") return "Full access to every client business and every admin page, and can add, change and remove platform admins and edit what restricted roles may do.";
  if (role === "super_admin") return "Full access to every client business and every admin page, except adding or removing admins and changing roles.";
  const def = roles?.roles?.find((r) => r.key === role);
  if (!def) return "Only the permissions set for this role in What each admin role can do, below. (They couldn't be loaded just now.)";
  const words = new Map((roles.catalog ?? []).map(([key, text]) => [key, text]));
  const list = (def.permissions ?? []).map((p) => words.get(p) ?? p);
  if (!list.length) return "No permissions yet: they can sign in, but see only Settings until a Zella Voice owner gives this role permissions.";
  return `Only: ${list.join("; ")}. Nothing else.`;
}
const loadRoles = () => callOwnerFunction("roles_get");

export default function UsersAccess({ me }) {
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [inviting, setInviting] = useState(false);
  const [invite, setInvite] = useState(NEW_INVITE);
  const [ownerAsk, setOwnerAsk] = useState(null);   // the admin an owner asks to make an owner
  // D-80: asking the other owner to remove or change an owner ({ admin, change })
  const [ownerChange, setOwnerChange] = useState(null);
  const [requestsKey, setRequestsKey] = useState(0);
  const [confirm, setConfirm] = useState(null);
  // { retry, code, error }: the server asked for a new authenticator code before this change (ACC-19)
  const [fresh, setFresh] = useState(null);
  // user id -> true for each admin whose change saved but whose devices weren't signed out; one retry each
  const [sessionRetry, setSessionRetry] = useState({});
  const clearRetry = (userId) => setSessionRetry((all) => { const next = { ...all }; delete next[userId]; return next; });
  const [roles, setRoles] = useState(null);
  useEffect(() => { let live = true; loadRoles().then((r) => live && setRoles(r)).catch(() => {}); return () => { live = false; }; }, []);

  const load = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      setData(await callOwnerFunction("admins_list"));
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    load();
  }, [load]);

  const isOwner = isPlatformOwner(data?.me);

  // onDone runs once after a success, whether it came on the first try or after a new code (the retry below)
  async function run(action, payload, success, onDone) {
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const result = await callOwnerFunction(action, payload);
      setNotice(success(result));
      // ACC-18: the change is saved but their devices weren't signed out: offer to try that again on its own
      // it stays until their devices are signed out or the owner dismisses it, whatever else is done meanwhile
      if (result?.sessionsWarning && payload?.userId) setSessionRetry((all) => ({ ...all, [payload.userId]: true }));
      if (action === "admin_sessions_end" && typeof result?.sessionsEnded === "number" && payload?.userId) clearRetry(payload.userId);
      setConfirm(null);
      setFresh(null);
      onDone?.();
      await load();
      return true;
    } catch (err) {
      if (needsFreshCode(err)) {
        // keep the confirmation: the same change runs again once a new code is entered
        setFresh({ retry: () => run(action, payload, success, onDone), code: "", error: "" });
        return false;
      }
      setError(friendlyError(err));
      return false;
    } finally {
      setBusy(false);
    }
  }

  async function submitInvite(event) {
    event.preventDefault();
    if (busy || checkEmail(invite.email, { required: true })) return;
    if (invite.role === "super_admin" && invite.reason.trim().length < 3) return;
    const label = ROLE_LABELS[invite.role] ?? invite.role;
    await run("admin_invite", { ...invite, email: invite.email.trim(), reason: invite.reason.trim() }, (r) =>
      r.resent
        ? `Invitation reemailed to ${r.email}. Their existing role was not changed.`
        : r.invited
        ? `Invitation emailed to ${r.email} as ${label}.`
        : `${r.email} already had a Zella Voice login and can now use the admin dashboard as ${label}.`,
    () => {
      setInviting(false);
      setInvite(NEW_INVITE);
    });
  }

  return (
    <section className="owner-page">
      <div className="owner-page-heading">
        <div>
          <div className="owner-eyebrow">Administration</div>
          <h1>Users & access</h1>
          <p>People who can use this Zella Voice admin dashboard. Business owners and staff are managed inside each business.</p>
        </div>
        {isOwner && (
          <button type="button" className="owner-primary-button" onClick={() => setInviting(true)} disabled={busy}>
            <Icon name="add" size="sm" />Add admin
          </button>
        )}
      </div>

      {notice && <div className="ic-notice" role="status">{notice}</div>}
      {isOwner && Object.keys(sessionRetry).map((userId) => {
        const who = (data?.admins ?? []).find((a) => a.user_id === userId)?.email ?? "This admin";
        return (
          <div key={userId} className="op-gap">
            <span className="op-muted">{who} wasn&apos;t signed out on every device. </span>
            <button type="button" className="owner-secondary-button op-small" disabled={busy} aria-label={`Sign ${who} out everywhere`}
              onClick={() => run("admin_sessions_end", { userId }, (r) => signedOutText(r) || `${who} was signed out on every device.`)}>
              Sign out everywhere
            </button>
            <button type="button" className="owner-secondary-button op-small" disabled={busy} aria-label={`Dismiss for ${who}`} onClick={() => clearRetry(userId)}>Dismiss</button>
          </div>
        );
      })}
      {error && <div className="owner-form-error op-gap" role="alert">{error}</div>}

      {data && !isOwner && (
        <div className="wiz-note op-gap">You can view platform admins. Only a Zella Voice owner can add or remove them.</div>
      )}

      {inviting && (
        <form className="wiz-section op-gap" onSubmit={submitInvite}>
          <div className="wiz-section-head">
            <div>
              <h3>Add a platform admin</h3>
              <p>What they can do depends on the role you choose below. If they don't have a Zella Voice login yet, they're emailed an invitation.</p>
            </div>
          </div>
          <div className="owner-form-grid">
            <div className="owner-field">
              <span>Email *</span>
              <EmailField value={invite.email} onChange={(email) => setInvite({ ...invite, email })} required />
            </div>
            <label className="owner-field">
              <span>Role</span>
              <select value={invite.role} onChange={(e) => setInvite({ ...invite, role: e.target.value })}>
                {INVITE_ROLES.map((r) => <option key={r} value={r}>{r === "super_admin" ? "Super admin: manages businesses and setup (needs a reason)" : `${ROLE_LABELS[r]}: only the permissions set for this role`}</option>)}
              </select>
            </label>
            {invite.role === "super_admin" && (
              <label className="owner-field">
                <span>Why they need Super admin *</span>
                <textarea rows={2} maxLength={300} required value={invite.reason} onChange={(e) => setInvite({ ...invite, reason: e.target.value })} />
                <small className="op-muted">Kept in the audit log and reviewed every quarter.</small>
              </label>
            )}
          </div>
          <p className="wiz-note op-gap">To make someone a Zella Voice owner, add them with another role first, then use Ask to make owner. The other Zella Voice owner approves it.</p>
          <p className="wiz-note op-gap" role="status" aria-live="polite" data-role-explanation>
            <strong>{ROLE_LABELS[invite.role]}:</strong> {roleExplanation(invite.role, roles)}
          </p>
          <div className="ic-actions">
            <button type="button" className="owner-secondary-button" onClick={() => setInviting(false)} disabled={busy}>Cancel</button>
            <button type="submit" className="owner-primary-button" disabled={busy || !invite.email.trim() || (invite.role === "super_admin" && invite.reason.trim().length < 3)}>
              {busy ? "Adding…" : "Add admin"}
            </button>
          </div>
        </form>
      )}

      {fresh && (
        <form className="us-fresh op-gap" aria-label="Confirm with your authenticator"
          onSubmit={async (e) => {
            e.preventDefault();
            setBusy(true);
            try { await verifyMfaCode(fresh.code); }
            catch (err) { setFresh({ ...fresh, error: err.message }); setBusy(false); return; }
            setBusy(false);
            await fresh.retry();
          }}>
          <div className="us-fresh-text">
            <Icon name="shield" className="us-fresh-icon" />
            <p>
              <strong>Confirm it's you.</strong> Changing admin access needs a new code. Enter the 6 digit code from your authenticator app.
              {fresh.error && <span className="us-fresh-error" role="alert">{fresh.error}</span>}
            </p>
          </div>
          <div className="us-fresh-actions">
            <label className="us-fresh-field" htmlFor="us-fresh-code">
              <span>Authenticator code</span>
              <input id="us-fresh-code" className="us-fresh-code" inputMode="numeric" autoComplete="one-time-code" maxLength={6} autoFocus
                value={fresh.code} onChange={(e) => setFresh({ ...fresh, code: e.target.value.replace(/\D/g, ""), error: "" })} disabled={busy} />
            </label>
            <button type="button" className="owner-secondary-button op-small" onClick={() => setFresh(null)} disabled={busy}>Cancel</button>
            <button type="submit" className="owner-primary-button op-small" disabled={busy || fresh.code.length !== 6}>
              {busy ? "Checking…" : "Confirm"}
            </button>
          </div>
        </form>
      )}

      {confirm && (
        <div className="ic-warning op-gap">
          <span>{confirm.message}{confirm.role ? ` ${roleExplanation(confirm.role, roles)}` : ""}</span>
          {confirm.needsReason && (
            <label className="owner-field">
              <span>Why they need Super admin (kept in the audit log)</span>
              <textarea rows={2} maxLength={300} value={confirm.reason ?? ""} onChange={(e) => setConfirm({ ...confirm, reason: e.target.value })} />
            </label>
          )}
          <div>
            <button type="button" className="owner-secondary-button op-small" onClick={() => setConfirm(null)} disabled={busy}>Cancel</button>
            <button type="button" className="owner-primary-button op-small" onClick={() => confirm.run(confirm.reason?.trim() ?? "")}
              disabled={busy || (confirm.needsReason && (confirm.reason ?? "").trim().length < 3)}>
              {busy ? "Saving…" : confirm.label}
            </button>
          </div>
        </div>
      )}

      <section className="owner-panel">
        <div className="owner-table-wrap" tabIndex={0}>
          <table className="owner-table">
            <thead>
              <tr><th>Admin</th><th>Role</th><th>Status</th><th>Last sign in</th><th>Added</th><th /></tr>
            </thead>
            <tbody>
              {(data?.admins ?? []).map((a) => (
                <tr key={a.user_id}>
                  <td>
                    <div className="owner-business-cell">
                      <strong>{a.email ?? a.user_id}{a.isYou ? " (you)" : ""}</strong>
                      {a.added_by && <span>Added by {a.added_by}</span>}
                    </div>
                  </td>
                  <td>
                    {a.platform_owner === true && a.is_active ? (
                      // either Zella Voice owner: their role and their place change only through the other owner (D-80)
                      // either Zella Voice owner shows as one, whatever the stored role (the server's flag, D-80)
                      <Pill tone="info">{ROLE_LABELS.zella_owner}</Pill>
                    ) : isOwner && !a.isYou && a.is_active ? (
                      <select
                        className="us-role"
                        value={a.role}
                        disabled={busy}
                        aria-label={`Role for ${a.email}`}
                        onChange={(e) => {
                          const role = e.target.value;
                          setConfirm({
                            message: `Change ${a.email} to ${ROLE_LABELS[role]}? ${SIGNED_OUT_EVERYWHERE}`,
                            role,
                            needsReason: role === "super_admin",
                            label: "Change role",
                            run: (reason) => run("admin_update", { userId: a.user_id, role, reason }, (r) => `${a.email} is now a ${ROLE_LABELS[role]}. ${signedOutText(r)}`.trim()),
                          });
                        }}
                      >
                        {a.role === "zella_owner" && <option value="zella_owner">Zella Voice owner</option>}
                        {INVITE_ROLES.map((r) => <option key={r} value={r}>{ROLE_LABELS[r]}</option>)}
                      </select>
                    ) : (
                      ROLE_LABELS[a.role] ?? a.role
                    )}
                    {a.can_approve && a.is_active && <> <Pill tone="neutral">Old approver mark</Pill></>}
                  </td>
                  <td><Pill tone={a.is_active ? "success" : "neutral"}>{a.is_active ? "Active" : "Removed"}</Pill></td>
                  <td>{a.last_sign_in_at ? timeAgo(a.last_sign_in_at) : "Never"}</td>
                  <td>{formatDate(a.created_at)}</td>
                  <td>
                    {/* the row's actions sit side by side with a gap, wrapping on a narrow screen (UsersAccess.css .us-actions) */}
                    <div className="us-actions">
                    {isOwner && a.is_active && a.platform_owner === true && (
                      <button type="button" className="op-link us-action" disabled={busy}
                        onClick={() => setOwnerChange({ admin: a, change: ownerChangeChoices(a)[0]?.value ?? "" })}>
                        {a.isYou ? "Ask to step down" : "Ask to remove or change"}
                      </button>
                    )}
                    {isOwner && !a.isYou && a.is_active && a.platform_owner !== true && (
                      <button type="button" className="op-link us-action" disabled={busy} onClick={() => setOwnerAsk(a)}>Ask to make owner</button>
                    )}
                    {/* Only the owner and the partner approve now (AA1); the server refuses to mark anyone else, so only
                        an old mark can be removed here. */}
                    {isOwner && !a.isYou && a.is_active && a.can_approve && (
                      <button type="button" className="op-link us-action" disabled={busy}
                        onClick={() => setConfirm({
                          message: `Remove the old approver mark from ${a.email}? It no longer lets them approve anything: only the two Zella Voice owners approve.`,
                          label: "Remove the mark",
                          run: () => run("admin_update", { userId: a.user_id, canApprove: false }, () => `${a.email} no longer has the old approver mark.`),
                        })}>
                        Remove old approver mark
                      </button>
                    )}
                    {isOwner && !a.isYou && !(a.is_active && a.platform_owner === true) && (
                      <button
                        type="button"
                        className={a.is_active ? "wiz-link-danger us-action" : "op-link"}
                        disabled={busy}
                        onClick={() =>
                          setConfirm(
                            a.is_active
                              ? {
                                  message: `Remove ${a.email}'s access to the Zella Voice admin dashboard? ${SIGNED_OUT_EVERYWHERE}`,
                                  label: "Remove access",
                                  run: () => run("admin_update", { userId: a.user_id, isActive: false }, (r) => `${a.email} no longer has admin access. ${signedOutText(r)}`.trim()),
                                }
                              : {
                                  message: `Give ${a.email} admin access again?`,
                                  label: "Restore access",
                                  run: () => run("admin_update", { userId: a.user_id, isActive: true }, () => `${a.email} has admin access again.`),
                                }
                          )
                        }
                      >
                        {a.is_active ? "Remove access" : "Restore access"}
                      </button>
                    )}
                    </div>
                  </td>
                </tr>
              ))}
              {!data?.admins?.length && (
                <tr><td colSpan={6}><div className="op-empty">{loading ? "Loading admins…" : !data ? "Couldn't load this list. Try again with Refresh, or reload the page." : "No platform admins found."}</div></td></tr>
              )}
            </tbody>
          </table>
        </div>
        <div className="owner-panel-footer">
          <span>{data ? `${data.admins?.filter((a) => a.is_active).length ?? 0} active admins` : loading ? "Loading admins…" : "Admins didn't load. Try again"}</span>
          <span>Zella Voice always keeps at least one active owner. Removing or changing an owner needs the two owners. You can ask to step down, but you can't approve that request or change your own access yourself.</span>
        </div>
      </section>

      {ownerAsk && (
        <GuardConfirm title={`Ask to make ${ownerAsk.email} a Zella Voice owner`} confirmLabel="Ask for approval" onClose={() => setOwnerAsk(null)}
          onConfirm={async ({ reason }) => {
            await callOwnerFunction("admin_owner_request", { userId: ownerAsk.user_id, reason });
            setNotice(`Asked. ${ownerAsk.email} becomes an owner once the other Zella Voice owner approves it. Nothing has changed yet.`);
            setRequestsKey((k) => k + 1);
          }}>
          <p>An owner can add and remove admins and change what every role may do. The other Zella Voice owner has to approve this; you can&apos;t approve it yourself.</p>
        </GuardConfirm>
      )}

      {ownerChange && (
        <GuardConfirm tone="danger" title={ownerChange.admin.isYou ? "Ask to step down as a Zella Voice owner" : `Ask to remove or change ${ownerChange.admin.email}`}
          confirmLabel="Ask the other owner" ready={Boolean(ownerChange.change)} onClose={() => setOwnerChange(null)}
          onConfirm={async ({ reason }) => {
            await callOwnerFunction("admin_owner_change_request", { userId: ownerChange.admin.user_id, change: ownerChange.change, reason });
            setNotice("Asked. Nothing changes until the other Zella Voice owner confirms it.");
            setRequestsKey((k) => k + 1);
          }}>
          <label className="owner-field">
            <span>What to ask for</span>
            <select value={ownerChange.change} onChange={(e) => setOwnerChange({ ...ownerChange, change: e.target.value })}>
              {ownerChangeChoices(ownerChange.admin).map((c) => <option key={c.value} value={c.value}>{c.label}</option>)}
            </select>
          </label>
          <p>Removing or changing a Zella Voice owner needs both owners: you ask, and the other owner confirms. You can&apos;t confirm it yourself. Zella Voice always keeps at least one owner.</p>
        </GuardConfirm>
      )}

      <AccessRequests catalog={roles?.catalog} refreshKey={requestsKey} onChanged={load} />

      <SecurityRefusals />
      <RolesAccess me={me} onAsked={() => setRequestsKey((k) => k + 1)} />
    </section>
  );
}
