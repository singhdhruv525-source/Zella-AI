import { useState } from "react";
import { supabase } from "../supabase";
import { friendly } from "../BusinessShared";
import { OffersPanel } from "../BusinessOffers";
import { Banner, Card, Confirm, Facts, Field, LoadState, Pill, SaveBar, Table, useAsync, useForm, when, words } from "./SettingsKit";

// Business Settings pages for default lead routing, website knowledge sources and offers, and the website form's code
// (forms, rules and questions are settings/crm/LeadsTab.jsx). Writes go through role-checked database functions, or straight to tables whose row level
// security allows only owners, admins and managers of this business (zella_settings_system.sql, sections 16-18).

const LEAD = ["owner", "admin", "manager"];
const MANAGE = ["owner", "admin"];
const SAY = {
  NOT_ALLOWED: "Your role can't change this. Ask an owner or admin.", "row-level security": "Your role can't change this. Ask an owner, admin or manager.",
  BAD_ORIGIN: "Each website must be just the address, like https://www.example.com (no page path).", TOO_MANY_ORIGINS: "Add up to 10 websites.",
  TARGET_NOT_ACTIVE: "That person isn't an active member of the team.", ROLES_REQUIRED: "Choose at least one role to share work with.",
  BAD_URL: "Enter your website address, like https://www.example.com.", TOO_MANY_SITES: "You can read up to 3 websites.",
  NOT_APPROVED: "Approve this website first.", BAD_INPUT: "Something in the form isn't valid.",
};
const say = (e) => { const m = e?.message ?? String(e); const k = Object.keys(SAY).find((c) => m.includes(c)); return k ? SAY[k] : friendly(e); };
async function rpc(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw new Error(say(error));
  return data;
}
const can = (w, roles) => roles.includes(w.role);

/* ---------- Website forms ---------- */

const ENDPOINT = `${import.meta.env.VITE_SUPABASE_URL ?? ""}/functions/v1/website-lead`;

export function snippet(key) {
  return `<form id="zella-lead">
  <input name="name" placeholder="Your name" required>
  <input name="phone" placeholder="Phone">
  <input name="email" type="email" placeholder="Email">
  <textarea name="message" placeholder="How can we help?"></textarea>
  <input name="website_url" tabindex="-1" autocomplete="off" aria-hidden="true" style="position:absolute;left:-9999px">
  <button>Send</button>
  <p id="zella-lead-status" role="status"></p>
</form>
<script>
document.getElementById("zella-lead").addEventListener("submit", async (e) => {
  e.preventDefault();
  const form = e.target, status = document.getElementById("zella-lead-status");
  const fields = Object.fromEntries(new FormData(form));
  const res = await fetch("${ENDPOINT}", {
    method: "POST", headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ key: "${key}", kind: "contact_form", ...fields, source: { page_url: location.href, referrer: document.referrer } }),
  }).catch(() => null);
  const out = res ? await res.json().catch(() => ({})) : {};
  status.textContent = out.message || (out.ok ? "Thank you." : "Something went wrong. Please call us.");
  if (out.ok) form.reset();
});
</script>`;
}

/* ---------- Automatic work assignment ---------- */

const MODES = [["round_robin", "Take turns", "New leads and callbacks go to each person in turn."], ["least_busy", "Least busy first", "Each goes to whoever has the fewest open leads and callbacks."],
  ["off", "Off", "Nothing is assigned automatically; lead rules that name a person still apply."]];

export function AssignmentSettings({ w }) {
  const state = useAsync(() => supabase.from("assignment_rules").select("mode, roles, unassigned_alert_minutes, updated_at").eq("business_id", w.id).maybeSingle()
    .then(({ data, error }) => { if (error) throw new Error(say(error)); return data; }), [w.id]);
  return <LoadState state={state}>{(r) => <AssignmentForm w={w} r={r} />}</LoadState>;
}

function AssignmentForm({ w, r }) {
  const edit = can(w, MANAGE);
  const form = useForm({ mode: r?.mode ?? "round_robin", roles: r?.roles ?? ["owner", "admin", "manager", "staff"], minutes: String(r?.unassigned_alert_minutes ?? 10) });
  const v = form.values;
  const toggleRole = (role) => form.set("roles")(v.roles.includes(role) ? v.roles.filter((x) => x !== role) : [...v.roles, role]);
  const minutes = Number(v.minutes);
  const ok = Number.isInteger(minutes) && minutes >= 5 && minutes <= 1440 && (v.mode === "off" || v.roles.length > 0);
  return (
    <Card title="Sharing new work" sub={r ? `Changed ${when(r.updated_at)}` : "Using the starting settings."}>
      {!edit && <Banner tone="warn">Only owners and admins can change this. You can see it.</Banner>}
      <fieldset disabled={!edit} style={{ border: 0, padding: 0, margin: 0 }}>
        <div className="zs-choice">
          {MODES.map(([k, label, text]) => (
            <label key={k} className={`zs-option ${v.mode === k ? "on" : ""}`}>
              <input type="radio" name="zs-assign-mode" checked={v.mode === k} onChange={() => form.set("mode")(k)} />
              <span><strong>{label}</strong><small>{text}</small></span>
            </label>
          ))}
        </div>
        <div className="zs-grid">
          <fieldset className="zs-field" style={{ border: 0, padding: 0, margin: 0 }}>
            <legend>Roles that take new work</legend>
            <div className="zs-actions">{["owner", "admin", "manager", "staff"].map((role) => (
              <label key={role} style={{ display: "inline-flex", gap: 6, alignItems: "center" }}>
                <input type="checkbox" checked={v.roles.includes(role)} onChange={() => toggleRole(role)} disabled={v.mode === "off"} />{words(role)}
              </label>
            ))}</div>
            <small>People marked away are skipped.</small>
          </fieldset>
          <Field label="Flag unassigned work after (minutes)" hint="5 to 1440." error={v.minutes && !(minutes >= 5 && minutes <= 1440) ? "Enter 5 to 1440." : ""}>
            <input value={v.minutes} onChange={form.set("minutes")} inputMode="numeric" />
          </Field>
        </div>
      </fieldset>
      {edit && <SaveBar form={form} disabled={!ok} onSave={() => form.save(async (x) => {
        const out = await rpc("zella_save_assignment_rules", { p_business_id: w.id, p_mode: x.mode, p_roles: x.roles, p_alert_minutes: Number(x.minutes) });
        return { roles: out.roles?.length ? out.roles : x.roles };
      })} />}
    </Card>
  );
}

/* ---------- Website knowledge sources ---------- */

const FREQUENCY = [[24, "Every day"], [72, "Every 3 days"], [168, "Every week"], [336, "Every 2 weeks"], [720, "Every month"]];

export function WebsiteSources({ w }) {
  const state = useAsync(() => Promise.all([
    rpc("zella_website_status", { p_business_id: w.id }),
    supabase.from("website_pages").select("id, url, title, first_seen_at").eq("business_id", w.id).eq("status", "pending").order("first_seen_at").limit(50)
      .then(({ data, error }) => { if (error) throw new Error(say(error)); return data ?? []; }),
  ]), [w.id]);
  const [url, setUrl] = useState("");
  const [busy, setBusy] = useState("");
  const [msg, setMsg] = useState({ text: "", error: "" });
  const [removing, setRemoving] = useState(null);
  const lead = can(w, LEAD); const manage = can(w, MANAGE);

  async function act(id, fn, done) {
    setBusy(id); setMsg({ text: "", error: "" });
    try { await fn(); setMsg({ text: done, error: "" }); state.reload(); } catch (err) { setMsg({ text: "", error: err.message }); } finally { setBusy(""); }
  }

  return (
    <LoadState state={state}>{([s, pending]) => (
      <>
        {!s.live && <Banner tone="warn">Reading websites isn't switched on for Zella Voice yet (it starts at go live). You can add and approve your site now; pages are read once it starts.</Banner>}
        <Banner tone="error">{msg.error}</Banner>
        {msg.text && <Banner tone="success">{msg.text}</Banner>}
        <Card title="Your websites" sub="Zella Voice reads approved pages and drafts answers for your AI receptionist. Drafts wait in Business knowledge until someone approves them.">
          <Facts rows={[["Pages being read", s.pages?.approved ?? 0], ["Found, waiting for a decision", s.pages?.pending ?? 0], ["Broken or missing", (s.pages?.broken ?? 0) + (s.pages?.missing ?? 0)],
            ["Draft answers waiting", s.drafts_waiting], ["Answers to recheck (page changed)", s.needs_check]]} />
          <Table rows={s.sources} empty="No websites added." columns={[["Website", (x) => x.url], ["State", (x) => <Pill tone={x.status === "active" ? "success" : "warning"}>{x.status === "pending_approval" ? "Waiting for approval" : words(x.status)}</Pill>],
            ["Checked", (x) => FREQUENCY.find(([h]) => h === x.frequency_hours)?.[1] ?? `Every ${x.frequency_hours} hours`], ["New pages", (x) => (x.auto_approve_new ? "Read automatically" : "Ask first")],
            ["Last read", (x) => (x.last_error ? <span className="zs-error-text">{x.last_error}</span> : when(x.last_crawl_at))],
            ["", (x) => manage && <SourceActions x={x} busy={busy === x.id} act={act} onRemove={() => setRemoving(x)} />]]} />
          {lead && (
            <form className="zs-actions" style={{ marginTop: 12 }} onSubmit={(e) => { e.preventDefault(); act("add", () => rpc("zella_website_add_source", { p_business_id: w.id, p_url: url }), manage ? "Added. Approve it to start reading." : "Added. An owner or admin needs to approve it."); setUrl(""); }}>
              <input aria-label="Website address" value={url} onChange={(e) => setUrl(e.target.value)} placeholder="https://www.example.com" style={{ minWidth: 260 }} />
              <button type="submit" className="zs-btn" disabled={!url.trim() || busy === "add"}>Add website</button>
            </form>
          )}
          {!lead && <p className="zs-muted">Owners, admins and managers can add websites.</p>}
        </Card>
        <Card title="Pages waiting for a decision" sub="Found on your site's sitemap. Only approved pages are read.">
          <Table rows={pending} empty="Nothing waiting." columns={[["Page", (p) => <a href={p.url} target="_blank" rel="noreferrer noopener">{p.title || p.url}</a>], ["Found", (p) => when(p.first_seen_at)],
            ["", (p) => lead && <div className="zs-actions">
              <button type="button" className="zs-btn sm primary" disabled={busy === p.id} onClick={() => act(p.id, () => rpc("zella_website_set_page", { p_page_id: p.id, p_approve: true }), "Page approved.")}>Read it</button>
              <button type="button" className="zs-btn sm" disabled={busy === p.id} onClick={() => act(p.id, () => rpc("zella_website_set_page", { p_page_id: p.id, p_approve: false }), "Page ignored.")}>Ignore</button></div>]]} />
        </Card>
        {removing && (
          <Confirm title={`Stop reading ${removing.url}?`} danger confirmLabel="Stop reading" onClose={() => setRemoving(null)}
            onConfirm={async () => { await rpc("zella_website_remove_source", { p_source_id: removing.id }); state.reload(); }}>
            Zella Voice stops reading this site and ignores its pages. Answers already made from it stay in Business knowledge for you to keep or archive.
          </Confirm>
        )}
      </>
    )}</LoadState>
  );
}

function SourceActions({ x, busy, act, onRemove }) {
  const [freq, setFreq] = useState(x.frequency_hours);
  const [auto, setAuto] = useState(x.auto_approve_new);
  if (x.status === "pending_approval") {
    return (
      <div className="zs-actions">
        <select aria-label="How often" value={freq} onChange={(e) => setFreq(Number(e.target.value))}>{FREQUENCY.map(([h, l]) => <option key={h} value={h}>{l}</option>)}</select>
        <label style={{ display: "inline-flex", gap: 6, alignItems: "center" }}><input type="checkbox" checked={auto} onChange={(e) => setAuto(e.target.checked)} />Read new pages automatically</label>
        <button type="button" className="zs-btn sm primary" disabled={busy} onClick={() => act(x.id, () => rpc("zella_website_approve_source", { p_source_id: x.id, p_auto_approve_new: auto, p_frequency_hours: freq }), "Approved. Zella Voice may read this site.")}>Approve: this is my site</button>
        <button type="button" className="zs-btn sm danger-outline" disabled={busy} onClick={onRemove}>Remove</button>
      </div>
    );
  }
  return (
    <div className="zs-actions">
      <select aria-label="How often" value={x.frequency_hours} disabled={busy} onChange={(e) => act(x.id, () => rpc("zella_website_set_source", { p_source_id: x.id, p_frequency_hours: Number(e.target.value) }), "Saved.")}>
        {FREQUENCY.map(([h, l]) => <option key={h} value={h}>{l}</option>)}
      </select>
      <button type="button" className="zs-btn sm" disabled={busy} onClick={() => act(x.id, () => rpc("zella_website_set_source", { p_source_id: x.id, p_auto_approve_new: !x.auto_approve_new }), "Saved.")}>
        {x.auto_approve_new ? "Ask before new pages" : "Read new pages automatically"}</button>
      <button type="button" className="zs-btn sm" disabled={busy} onClick={() => act(x.id, () => rpc("zella_website_set_source", { p_source_id: x.id, p_paused: x.status !== "paused" }), x.status === "paused" ? "Reading again." : "Paused.")}>
        {x.status === "paused" ? "Resume" : "Pause"}</button>
      <button type="button" className="zs-btn sm danger-outline" disabled={busy} onClick={onRemove}>Stop reading</button>
    </div>
  );
}

/* ---------- Offers ---------- */

export function BusinessOffersSettings({ w }) {
  if (!can(w, MANAGE)) return <Banner tone="warn">Offers from Zella Voice are shown to owners and admins. Ask your business owner.</Banner>;
  return (
    <>
      <OffersPanel workspace={w} />
      <Card title="How offers work">
        <Facts rows={[["Who qualifies", "Zella Voice checks your plan, size and industry when you claim"], ["Claiming", w.role === "owner" ? "You can claim offers and enter promo codes" : "Only the business owner can claim; admins can see offers"],
          ["Price changes", "None until the payment provider confirms the payment"], ["Unpaid claims", "Released after the hold period, so they don't count"]]} />
      </Card>
    </>
  );
}
