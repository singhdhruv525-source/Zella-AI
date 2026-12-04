// Industry configuration's "Colors and picture" card (admin redesign "industry spaces"): an industry's tint, deep, ink
// and picture, with a live preview of its space card. Saved through zella_admin_industry_identity_save, which checks
// the shape, platform.configure and ink on tint contrast (4.5:1) and writes the audit row; this card only shows the
// same contrast so the admin sees the problem before saving.
import { useEffect, useState } from "react";
import "./spaces.css";
import { rpc } from "../adminOps";
import IndustrySpaceCard from "./IndustrySpaceCard.jsx";
import { ART_KEYS, contrastLabel, contrastRatio, identityOf } from "./identity.js";

const ART_WORDS = {
  salon: "Salon", spa: "Spa", dental: "Dental", health: "Health", plumbing: "Plumbing", electrical: "Electrical", hvac: "Heating and cooling",
  cleaning: "Cleaning", home: "Home services", landscaping: "Landscaping", pest: "Pest control", vet: "Veterinary", fitness: "Fitness",
  legal: "Legal", finance: "Finance", insurance: "Insurance", realestate: "Real estate", property: "Property", restaurant: "Restaurant",
  hospitality: "Hospitality", travel: "Travel", auto: "Automotive", education: "Education", childcare: "Childcare", photo: "Photography",
  retail: "Retail", professional: "Professional services", generic: "General",
};
const ERRORS = {
  CONTRAST_TOO_LOW: "The text color is too light on this background to read. Choose a darker text color or a lighter background.",
  INVALID_IDENTITY: "A color or the picture isn't valid. Check them and try again.",
  NOT_ALLOWED: "Only Zella Voice admins who can configure the platform can change an industry's colors.",
  NOT_FOUND: "This industry no longer exists. Reload the page.",
};

// onDirtyChange(changed): told whether the colors differ from what is saved, so the page's switch and reload guards
// include them (UX-5)
export default function IdentityEditor({ industry, canEdit, onSaved, onDirtyChange }) {
  const saved = identityOf(industry);
  const [draft, setDraft] = useState(saved);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const [error, setError] = useState("");
  // the page keys this card by industry, so a different industry starts a fresh draft
  const ratio = contrastRatio(draft.ink, draft.tint);
  const readable = ratio >= 4.5;
  const changed = JSON.stringify(draft) !== JSON.stringify(saved);
  useEffect(() => {
    onDirtyChange?.(changed);
    return () => onDirtyChange?.(false);
  }, [changed, onDirtyChange]);
  const set = (key) => (e) => setDraft((d) => ({ ...d, [key]: key === "art" ? e.target.value : e.target.value.toUpperCase() }));

  async function save() {
    setBusy(true); setNotice(""); setError("");
    try {
      const r = await rpc("zella_admin_industry_identity_save", { p_industry_id: industry.id, p_identity: draft });
      setNotice(r?.changed === false ? "Nothing changed." : "Colors and picture saved.");
      onSaved?.(r?.identity ?? draft);
    } catch (e) {
      setError(ERRORS[e?.message] ?? ERRORS[String(e?.message ?? "").split(":")[0]] ?? String(e?.message ?? "That didn't work. Try again."));
    } finally { setBusy(false); }
  }

  return (
    <section className="wiz-section sp-identity" aria-labelledby="sp-identity-title">
      <h3 id="sp-identity-title">Colors and picture</h3>
      <p className="op-muted">How {industry.name} looks across the admin: its space on the Overview and the badge on each of its businesses.</p>
      <div className="sp-identity-grid">
        <div className="sp-identity-fields">
          <label className="owner-field"><span>Background</span><input type="color" value={draft.tint} onChange={set("tint")} disabled={!canEdit || busy} /></label>
          <label className="owner-field"><span>Shapes</span><input type="color" value={draft.deep} onChange={set("deep")} disabled={!canEdit || busy} /></label>
          <label className="owner-field"><span>Text</span><input type="color" value={draft.ink} onChange={set("ink")} disabled={!canEdit || busy} /></label>
          <label className="owner-field"><span>Picture</span>
            <select value={draft.art} onChange={set("art")} disabled={!canEdit || busy}>
              {ART_KEYS.map((k) => <option key={k} value={k}>{ART_WORDS[k] ?? k}</option>)}
            </select>
          </label>
          <p className={readable ? "op-muted" : "owner-form-error"} role={readable ? undefined : "alert"}>
            Text contrast is {contrastLabel(ratio)} to 1. {readable ? "That's easy to read." : "It needs at least 4.5 to 1 to be easy to read."}
          </p>
          {canEdit ? (
            <div className="ic-actions">
              <button type="button" className="owner-primary-button" onClick={save} disabled={busy || !changed || !readable}>{busy ? "Saving…" : "Save colors and picture"}</button>
            </div>
          ) : <p className="op-muted">Only Zella Voice admins who can configure the platform can change these.</p>}
          {notice && <div className="ic-notice" role="status">{notice}</div>}
          {error && <div className="owner-form-error" role="alert">{error}</div>}
        </div>
        <div className="sp-identity-preview" aria-label="Preview">
          <IndustrySpaceCard industry={{ industry_id: industry.id, name: industry.name, identity: draft, live: 1, needs_you: 0, calls_today: 0, businesses: 1, business_list: [{ id: "preview", name: `Your ${industry.name} business`, live: true }] }} />
        </div>
      </div>
    </section>
  );
}
