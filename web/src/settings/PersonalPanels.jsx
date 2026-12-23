import { useEffect, useRef, useState } from "react";
import { supabase } from "../supabase";
import { passwordProblems } from "../formValidation";
import { authErrorIs } from "../authCodes";
import { changeAdminPassword, finishMfaEnrollment, mfaStatus, removeMfaFactor, startMfaEnrollment } from "../mfa";
import { Banner, Card, Confirm, Facts, Field, LoadState, SaveBar, Table, useAsync, useForm, when } from "./SettingsKit";
import { friendly } from "../BusinessShared";
import { TimeZoneSelect } from "../formFields";
import { applyOwnZone, deviceZone, savedZoneFrom, zoneName } from "../lib/time";

// Personal settings shared by admins and business users: they only ever touch
// the signed-in person's own account.

const say = (error) => {
  const m = error?.message ?? String(error);
  const codes = {
    BAD_PHONE: "Enter the mobile number with its country code, for example +1 555 123 4567.",
    USE_SIGN_OUT: "That's this device. Use Sign out instead.",
    NO_SESSION: "Your session ended. Sign in again.",
    NOT_SIGNED_IN: "Your session ended. Sign in again.",
    BAD_AVATAR_URL: "Upload the picture here so it's stored with Zella Voice.",
  };
  const code = Object.keys(codes).find((k) => m.includes(k));
  return code ? codes[code] : /does not exist|schema cache|Could not find the function/i.test(m) ? "This isn't switched on yet. Ask the Zella Voice team." : m;
};

async function rpc(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw new Error(say(error));
  return data;
}

// Uploads an image to the brand-assets bucket and returns its public address.
export async function uploadImage(path, file) {
  if (!["image/png", "image/jpeg", "image/webp"].includes(file.type)) throw new Error("Choose a PNG, JPEG or WebP image.");
  if (file.size > 2 * 1024 * 1024) throw new Error("The image must be 2 MB or smaller.");
  const ext = file.type === "image/png" ? "png" : file.type === "image/webp" ? "webp" : "jpg";
  const full = `${path}-${Date.now()}.${ext}`;
  const { error } = await supabase.storage.from("brand-assets").upload(full, file, { contentType: file.type, upsert: false });
  if (error) throw new Error(/bucket not found/i.test(error.message) ? "Picture upload isn't switched on yet. Ask the Zella Voice team." : /row-level security|unauthorized/i.test(error.message) ? "You don't have permission to upload this image." : error.message);
  return supabase.storage.from("brand-assets").getPublicUrl(full).data.publicUrl;
}

export function MyProfilePanel({ email }) {
  const state = useAsync(async () => {
    const { data: { user } } = await supabase.auth.getUser();
    return { user, profile: (await rpc("zella_my_profile")) ?? {} };
  }, []);
  return <LoadState state={state}>{(d) => <ProfileForm email={email} user={d.user} profile={d.profile} onSaved={state.reload} />}</LoadState>;
}

function ProfileForm({ email, user, profile, onSaved }) {
  const form = useForm({ first: profile.first_name ?? "", last: profile.last_name ?? "", phone: profile.phone ?? "" });
  const [avatar, setAvatar] = useState(profile.avatar_url ?? null);
  const [pic, setPic] = useState({ busy: false, error: "" });
  async function upload(file) {
    if (!file) return;
    setPic({ busy: true, error: "" });
    try {
      const url = await uploadImage(`user/${user.id}/avatar`, file);
      setAvatar(await rpc("zella_set_my_avatar", { p_url: url }));
      setPic({ busy: false, error: "" });
    } catch (err) {
      setPic({ busy: false, error: err.message });
    }
  }
  return (
    <>
      <Card title="Your details" sub={`Signed in as ${email}. Your email is your sign in and can't be changed here.`}>
        <div className="zs-grid">
          <Field label="First name"><input value={form.values.first} onChange={form.set("first")} maxLength={100} autoComplete="given-name" /></Field>
          <Field label="Last name"><input value={form.values.last} onChange={form.set("last")} maxLength={100} autoComplete="family-name" /></Field>
          <Field label="Mobile number" hint="With country code. Used for urgent text alerts you switch on." full>
            <input value={form.values.phone} onChange={form.set("phone")} placeholder="+15551234567" inputMode="tel" autoComplete="tel" />
          </Field>
        </div>
        <SaveBar form={form} onSave={() => form.save(async (v) => {
          await rpc("zella_save_my_profile", { p_first_name: v.first, p_last_name: v.last, p_phone: v.phone.replace(/[\s()-]/g, "") || null });
          onSaved();
        })} />
      </Card>
      <Card title="Profile picture" sub="PNG, JPEG or WebP, up to 2 MB.">
        <ul className="zs-rows"><li>
          <div>{avatar ? <img src={avatar} alt="" width="56" height="56" style={{ borderRadius: "50%", objectFit: "cover" }} /> : <small>No picture yet.</small>}</div>
          <label className="zs-btn sm">{pic.busy ? "Uploading…" : avatar ? "Replace" : "Upload"}
            <input type="file" accept="image/png,image/jpeg,image/webp" hidden disabled={pic.busy} onChange={(e) => upload(e.target.files?.[0])} />
          </label>
          {avatar && <button type="button" className="zs-btn sm" disabled={pic.busy} onClick={async () => { try { setAvatar(await rpc("zella_set_my_avatar", { p_url: null })); } catch (err) { setPic({ busy: false, error: err.message }); } }}>Remove</button>}
        </li></ul>
        <Banner tone="error">{pic.error}</Banner>
      </Card>
      <Card title="Language and time">
        <Facts rows={[["Language", "English (US). Other languages aren't available yet."],
          ["Business times", "Each business's screens show its own time zone and name it. Its days, totals and opening hours always follow that zone."]]} />
        <YourTimeZone zone={profile.display_timezone ?? null} />
      </Card>
    </>
  );
}

// The person's own time zone (owner decision AA23): display only. It is shown as "your time" beside a business's time
// when the two differ, and the Zella Voice admin shows its times in it. It never changes a business's days, totals,
// picked dates or opening hours (PRV-1: that is its whole purpose). Until the database has it, the device's zone is used.
function YourTimeZone({ zone }) {
  const [value, setValue] = useState(zone ?? "");
  const [saved, setSaved] = useState(zone ?? "");
  const [state, setState] = useState({ busy: false, text: "", error: "" });
  const device = deviceZone();
  async function save(next) {
    setState({ busy: true, text: "", error: "" });
    // the account that saves: the answer becomes "your time" only while it is still the one signed in
    const signedIn = async () => { try { return (await supabase.auth.getSession())?.data?.session?.user?.id ?? null; } catch { return null; } };
    const startedBy = await signedIn();
    const { data, error } = await supabase.rpc("zella_save_my_display_timezone", { p_zone: next || null });
    if (error) {
      // the saved choice stays on screen, so choosing again retries
      setValue(saved);
      const missing = error.code === "PGRST202" || /could not find/i.test(error.message ?? "");
      setState({ busy: false, text: "", error: missing ? "Choosing your own time zone needs the latest Zella Voice update. Nothing was saved; this device's time zone is used." : error.message?.includes("BAD_TIMEZONE") ? "That time zone isn't one we know. Nothing was saved." : friendly(error) });
      return;
    }
    // only an answer that says what was saved is reported as saved; anything else keeps the zone as it was
    const result = savedZoneFrom(data);
    if (!result.ok) {
      setValue(saved);
      setState({ busy: false, text: "", error: "We couldn't confirm the save. Your time zone is unchanged here; reload to see what is stored." });
      return;
    }
    const z = result.zone;
    setSaved(z); setValue(z); applyOwnZone(startedBy, await signedIn(), z);
    setState({ busy: false, text: z ? `Saved. Your time is shown in ${zoneName(z)}.` : `Saved. Your time follows this device (${zoneName(device)}).`, error: "" });
  }
  return (
    <div className="zs-grid">
      <Field label="Your time zone" hint={`Shown as "your time" next to a business's time when they differ. It never changes a business's hours or days. ${saved ? "" : `Now: this device's, ${zoneName(device)}.`}`} full>
        <select value={value ? "chosen" : "device"} disabled={state.busy} onChange={(e) => { if (e.target.value === "device") { setValue(""); save(""); } else { setValue(saved || device); if (!saved) save(device); } }}>
          <option value="device">Follow this device</option>
          <option value="chosen">Choose a time zone</option>
        </select>
      </Field>
      {value && <div className="zs-field full"><span>Time zone</span><TimeZoneSelect label="Your time zone" value={value} disabled={state.busy} onChange={(z) => { setValue(z); save(z); }} /></div>}
      <Banner tone="success">{state.text}</Banner><Banner tone="error">{state.error}</Banner>
    </div>
  );
}

export function AccountSecurityPanel({ email, adminRequired = false }) {
  return (
    <>
      <PasswordCard email={email} admin={adminRequired} />
      <MfaCard required={adminRequired} />
      <SessionsCard />
    </>
  );
}

function PasswordCard({ email, admin = false }) {
  const form = useForm({ password: "", confirm: "", code: "" });
  const [sent, setSent] = useState("");
  const missing = form.values.password ? passwordProblems(form.values.password) : [];
  return (
    <Card title="Password">
      <div className="zs-grid">
        <Field label="New password" error={missing.length ? `Still needs: ${missing.join(", ")}` : ""}>
          <input type="password" value={form.values.password} onChange={form.set("password")} autoComplete="new-password" />
        </Field>
        <Field label="Confirm new password" error={form.values.confirm && form.values.confirm !== form.values.password ? "The two passwords don't match." : ""}>
          <input type="password" value={form.values.confirm} onChange={form.set("confirm")} autoComplete="new-password" />
        </Field>
        {admin && (
          <Field label="Code from your authenticator app" hint="Admins confirm a password change with a new code.">
            <input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={form.values.code} onChange={form.set("code")} />
          </Field>
        )}
      </div>
      <SaveBar form={form} label="Change password" disabled={missing.length > 0 || form.values.password !== form.values.confirm || (admin && !/^\d{6}$/.test(form.values.code))}
        onSave={() => form.save(async (v) => {
          if (admin) {
            // ACC-30: through the server, audited, after a new code (ACC-19)
            await changeAdminPassword(v.password, v.code);
            return { password: "", confirm: "", code: "" };
          }
          const { error } = await supabase.auth.updateUser({ password: v.password });
          if (error) throw new Error(authErrorIs(error, "signInAgain") ? "For safety, use the email link below to change it." : error.message);
          return { password: "", confirm: "", code: "" };
        }, "Password changed.")} />
      <p className="zs-muted">
        Or <button type="button" className="zs-link" onClick={async () => {
          const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo: `${window.location.origin}/welcome` });
          setSent(error ? `Couldn't send: ${error.message}` : `A link is on its way to ${email}.`);
        }}>email me a link</button> to change it. {sent}
      </p>
    </Card>
  );
}

// required: the page says this person is a Zella Voice admin. The card also asks the database, so the same rule as
// removeMfaFactor (mfa.js) applies on business settings pages too: an admin removes an authenticator with a code,
// through the server, and can't remove the last one.
// Until the role is known (or when it can't be read) removing is not offered: an admin without the code field would be
// refused by removeMfaFactor anyway.
function MfaCard({ required: requiredByPage = false }) {
  const [role, setRole] = useState(requiredByPage ? "admin" : "checking");   // "checking" | "admin" | "member" | "error"
  const [roleTry, setRoleTry] = useState(0);
  useEffect(() => {
    if (requiredByPage) { setRole("admin"); return undefined; }
    let live = true;
    setRole("checking");
    supabase.rpc("zella_admin_role").then(
      ({ data, error }) => { if (live) setRole(error ? "error" : data ? "admin" : "member"); },
      () => { if (live) setRole("error"); });
    return () => { live = false; };
  }, [requiredByPage, roleTry]);
  const required = role === "admin";
  const roleKnown = role === "admin" || role === "member";
  // the role is read again just before the dialog opens (access may have changed while the page was open), so the
  // dialog asks for a code exactly when the removal will need one; Remove stays off while it is read
  const removeOpener = useRef(null);   // the Remove button that opened the dialog, to take focus back when it closes
  // after a removal that button's row is gone: focus goes to this note instead, which stays in the card
  const removedNote = useRef(null);
  const [removedText, setRemovedText] = useState("");
  const openRemove = async (f, count, button) => {
    removeOpener.current = button;
    if (requiredByPage) { setRemoving(f); return; }
    setRole("checking");
    const { data, error } = await supabase.rpc("zella_admin_role").then((r) => r, () => ({ error: true }));
    setRole(error ? "error" : data ? "admin" : "member");
    // an admin's last authenticator stays (the row then says Required for admins)
    if (!error && !(data && count < 2)) setRemoving(f);
  };
  const state = useAsync(mfaStatus, []);
  const [setup, setSetup] = useState(null);
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [removing, setRemoving] = useState(null);
  const [removeCode, setRemoveCode] = useState("");
  const [existingCode, setExistingCode] = useState("");
  const step = async (fn) => {
    setBusy(true);
    setError("");
    try { await fn(); } catch (err) { setError(friendly(err)); } finally { setBusy(false); }
  };
  return (
    <Card title="Two step sign in" sub="After your password, enter a code from an authenticator app (Google Authenticator, 1Password, Authy and similar).">
      <p ref={removedNote} tabIndex={-1} role="status" className="zs-muted" style={removedText ? undefined : { position: "absolute", width: 1, height: 1, overflow: "hidden", clip: "rect(0 0 0 0)" }}>{removedText}</p>
      <LoadState state={state}>{(s) => (
        <>
          <Facts rows={[["Status", s.enrolled ? "On" : "Off"], ["This session", s.level === "aal2" ? "Verified with a code" : "Password only"]]} />
          {s.enrolled && s.factors.map((f) => (
            <div key={f.id} className="zs-savebar">
              <span className="zs-savebar-state">{f.friendly_name || "Authenticator app"}, added {when(f.created_at)}</span>
              {/* every Zella Voice admin needs two step sign in (ACC-01): the last authenticator can't be removed here */}
              {required && s.factors.length < 2
                ? <span className="zs-muted">Required for admins</span>
                : <button type="button" className="zs-btn danger-outline sm" disabled={!roleKnown} title={roleKnown ? undefined : "Checking your account first"} onClick={(e) => openRemove(f, s.factors.length, e.currentTarget)}>Remove</button>}
            </div>
          ))}
          {role === "error" && (
            <Banner tone="error">
              Your account couldn&apos;t be checked, so authenticators can&apos;t be removed right now.{" "}
              <button type="button" className="zs-link" onClick={() => setRoleTry((n) => n + 1)}>Try again</button>
            </Banner>
          )}
          {required && <p className="zs-muted">Every Zella Voice admin needs two step sign in. To change phones, add the new authenticator first, then remove the old one.</p>}
          {!setup && required && s.enrolled && s.factors.length < 3 && (
            <div className="zs-grid">
              <Field label="Code from your existing authenticator app">
                <input inputMode="numeric" autoComplete="one-time-code" maxLength={7} value={existingCode} onChange={(e) => setExistingCode(e.target.value)} />
              </Field>
            </div>
          )}
          {(!s.enrolled || (required && s.factors.length < 3)) && !setup && <button type="button" className="zs-btn primary" style={{ marginTop: 12 }}
            disabled={busy || (s.enrolled && !/^\d{6}$/.test(existingCode.replace(/\s/g, "")))}
            onClick={() => step(async () => {
              const proof = s.enrolled ? existingCode : null;
              setExistingCode("");
              setSetup(await startMfaEnrollment(proof));
            })}>{s.enrolled ? "Add another authenticator app" : "Set up an authenticator app"}</button>}
          {setup && (
            <div style={{ marginTop: 12 }}>
              <p className="zs-muted">Scan this with your authenticator app, or type the key in by hand. Then enter the six digit code it shows.</p>
              <img src={setup.qr} alt="QR code for your authenticator app" width="180" height="180" />
              <p className="zs-muted">Key: <code>{setup.secret}</code></p>
              <div className="zs-grid">
                <Field label="Code from the app"><input inputMode="numeric" autoComplete="one-time-code" maxLength={7} value={code} onChange={(e) => setCode(e.target.value)} /></Field>
              </div>
              <div className="zs-savebar">
                <span className="zs-savebar-state" />
                <button type="button" className="zs-btn" onClick={() => { setSetup(null); setCode(""); }} disabled={busy}>Cancel</button>
                <button type="button" className="zs-btn primary" disabled={busy} onClick={() => step(async () => {
                  try { await finishMfaEnrollment(setup.factorId, code); }
                  catch (err) {
                    // the check may have turned it on without an answer: read the status again, and if it is on, close the set up
                    if (err?.maybeOn) {
                      state.reload();
                      const now = await mfaStatus().catch(() => null);
                      if (now?.factors?.some((f) => f.id === setup.factorId)) { setSetup(null); setCode(""); return; }
                    }
                    throw err;
                  }
                  setSetup(null); setCode(""); state.reload();
                })}>Turn on</button>
              </div>
            </div>
          )}
          <Banner tone="error">{error}</Banner>
        </>
      )}</LoadState>
      {removing && <Confirm title={required ? "Remove this authenticator?" : "Remove two step sign in?"} danger confirmLabel="Remove"
        onClose={() => { setRemoving(null); setRemoveCode(""); setTimeout(() => { if (removeOpener.current?.isConnected) removeOpener.current.focus(); }, 0); }}
        onConfirm={async () => { await removeMfaFactor(removing.id, { admin: required, code: removeCode }); setRemoveCode(""); removeOpener.current = removedNote.current; setRemovedText("Authenticator removed."); state.reload(); }}>
        {required ? (
          <>
            <p>Your other authenticator app keeps working. Enter a code from the authenticator app you sign in with to confirm.</p>
            <Field label="Code from your authenticator app">
              <input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={removeCode} onChange={(e) => setRemoveCode(e.target.value.replace(/\D/g, ""))} autoFocus />
            </Field>
          </>
        ) : "Signing in will need only your password again."}
      </Confirm>}
    </Card>
  );
}

function SessionsCard() {
  const state = useAsync(() => rpc("zella_my_sessions"), []);
  const [notice, setNotice] = useState({ text: "", error: "" });
  const [confirmAll, setConfirmAll] = useState(false);
  const device = (ua) => {
    if (!ua) return "Unknown device";
    const browser = /Edg\//.test(ua) ? "Edge" : /Chrome\//.test(ua) ? "Chrome" : /Firefox\//.test(ua) ? "Firefox" : /Safari\//.test(ua) ? "Safari" : "Browser";
    const os = /iPhone|iPad/.test(ua) ? "iOS" : /Android/.test(ua) ? "Android" : /Mac OS X/.test(ua) ? "Mac" : /Windows/.test(ua) ? "Windows" : /Linux/.test(ua) ? "Linux" : "";
    return `${browser}${os ? ` on ${os}` : ""}`;
  };
  async function revoke(s) {
    try {
      await rpc("zella_revoke_my_session", { p_session_id: s.id });
      setNotice({ text: "Signed out of that device. It can't refresh its sign in anymore; an open page there stops working within the hour.", error: "" });
      state.reload();
    } catch (err) { setNotice({ text: "", error: err.message }); }
  }
  return (
    <Card title="Devices and sessions" sub="Where you're signed in, newest activity first. Ended sessions drop off this list."
      actions={<button type="button" className="zs-btn sm" onClick={() => setConfirmAll(true)}>Sign out other devices</button>}>
      <Banner tone="success">{notice.text}</Banner>
      <Banner tone="error">{notice.error}</Banner>
      <LoadState state={state}>{(rows) => (
        <Table rows={rows} empty="No sessions found." columns={[
          ["Device", (s) => <>{device(s.user_agent)}{s.current && <>, <strong>this device</strong></>}</>],
          ["Signed in", (s) => when(s.created_at)],
          ["Last active", (s) => when(s.last_active_at)],
          ["IP address", (s) => s.ip ?? "None"],
          ["Code used", (s) => (s.aal === "aal2" ? "Yes" : "No")],
          ["", (s) => (s.current ? null : <button type="button" className="zs-btn sm" onClick={() => revoke(s)}>Sign out</button>)],
        ]} />
      )}</LoadState>
      {confirmAll && <Confirm title="Sign out of every other device?" confirmLabel="Sign out others" onClose={() => setConfirmAll(false)}
        onConfirm={async () => {
          // Through the database, so it is audited (ACC-30); before sql/zella_admin_sessions.sql is applied, Supabase Auth
          // signs the other devices out as before, without the audit entry.
          const { data: ended, error: rpcError } = await supabase.rpc("zella_revoke_my_other_sessions");
          if (rpcError) {
            // only PGRST202 (the function is missing, or PostgREST's schema cache hasn't caught up) falls back to
            // Supabase Auth's own sign out, which works but writes no audit entry; any error raised while the
            // function ran is shown instead of falling back
            const missing = rpcError.code === "PGRST202" || /Could not find the function/i.test(rpcError.message ?? "");
            if (!missing) throw new Error(/NO_SESSION/.test(rpcError.message ?? "") ? "This device's session couldn't be found. Sign in again, then try once more." : say(rpcError));
            const { error } = await supabase.auth.signOut({ scope: "others" });
            if (error) throw error;
          }
          setNotice({ text: ended === 0 ? "You weren't signed in anywhere else. This device stays signed in." : "Signed out everywhere else. This device stays signed in.", error: "" });
          state.reload();
        }}>You stay signed in here.</Confirm>}
    </Card>
  );
}

export function SignOutPanel({ onSignOut, signOutError, who }) {
  const [open, setOpen] = useState(false);
  return (
    <Card title="Sign out" sub={`Signs ${who} out of this device only. Other people and the subscription aren't affected.`}>
      <button type="button" className="zs-btn primary" onClick={() => setOpen(true)}>Sign out</button>
      {open && <Confirm title="Sign out of Zella Voice?" confirmLabel="Sign out" onClose={() => setOpen(false)} onConfirm={onSignOut} keepOpenOnFalse>
        <p>You'll go back to the sign in page.</p>
        {signOutError && <Banner tone="error">{signOutError}</Banner>}
      </Confirm>}
    </Card>
  );
}
