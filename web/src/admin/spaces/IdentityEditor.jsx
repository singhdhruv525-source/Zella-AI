// Industry configuration's "Picture" card (admin redesign "industry spaces"): the picture that tells an industry apart,
// with a live preview of its space card. Industries share the Zella Voice palette, so their colors are no longer
// edited (owner, 13 Dec 2026, D-287): the stored colors stay in the database as they are and are sent back unchanged.
// Saved through zella_admin_industry_identity_save, which checks the shape and platform.configure and writes the
// audit row.
import { useEffect, useState } from "react";
import "./spaces.css";
import { supabase } from "../../supabase";
import IndustrySpaceCard from "./IndustrySpaceCard.jsx";
import { ART_KEYS, identityOf, identitySaveError } from "./identity.js";

const ART_WORDS = {
  salon: "Salon", spa: "Spa", dental: "Dental", health: "Health", plumbing: "Plumbing", electrical: "Electrical", hvac: "Heating and cooling",
  cleaning: "Cleaning", home: "Home services", landscaping: "Landscaping", pest: "Pest control", vet: "Veterinary", fitness: "Fitness",
  legal: "Legal", finance: "Finance", insurance: "Insurance", realestate: "Real estate", property: "Property", restaurant: "Restaurant",
  hospitality: "Hospitality", travel: "Travel", auto: "Automotive", education: "Education", childcare: "Childcare", photo: "Photography",
  retail: "Retail", professional: "Professional services", generic: "General",
};

// onDirtyChange(changed): told whether the picture differs from what is saved, so the page's switch and reload guards
// include it (UX-5)
export default function IdentityEditor({ industry, canEdit, onSaved, onDirtyChange }) {
  const saved = identityOf(industry);
  // only the admin's own pick is held; until then the picture follows the saved one, so a refresh that brings a newer
  // saved picture never reads as a change (and a save never writes the older one back)
  const [picked, setPicked] = useState(null);
  const art = picked ?? saved.art;
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const [error, setError] = useState("");
  // the page keys this card by industry, so a different industry starts a fresh draft
  const draft = { ...saved, art };
  const changed = picked !== null && picked !== saved.art;
  useEffect(() => {
    onDirtyChange?.(changed);
    return () => onDirtyChange?.(false);
  }, [changed, onDirtyChange]);

  async function save() {
    setBusy(true); setNotice(""); setError("");
    try {
      // the raw answer, so the database's error code is mapped here (adminOps' rpc rewords it first)
      const { data: r, error: rpcError } = await supabase.rpc("zella_admin_industry_identity_save", { p_industry_id: industry.id, p_identity: { ...saved, art } });
      if (rpcError) throw rpcError;
      setNotice(r?.changed === false ? "Nothing changed." : "Picture saved.");
      onSaved?.(r?.identity ?? draft);
      setPicked(null);
    } catch (e) {
      console.error("Industry picture wasn't saved", e);
      setError(identitySaveError(e));
    } finally { setBusy(false); }
  }

  return (
    <section className="wiz-section sp-identity" aria-labelledby="sp-identity-title">
      <h3 id="sp-identity-title">Picture</h3>
      <p className="op-muted">How {industry.name} is told apart across the admin: its space on the Overview and the badge on each of its businesses.</p>
      <div className="sp-identity-grid">
        <div className="sp-identity-fields">
          <label className="owner-field"><span>Picture</span>
            <select value={art} onChange={(e) => setPicked(e.target.value)} disabled={!canEdit || busy}>
              {ART_KEYS.map((k) => <option key={k} value={k}>{ART_WORDS[k] ?? k}</option>)}
            </select>
          </label>
          {canEdit ? (
            <div className="ic-actions">
              <button type="button" className="owner-primary-button" onClick={save} disabled={busy || !changed}>{busy ? "Saving…" : "Save picture"}</button>
            </div>
          ) : <p className="op-muted">Only Zella Voice admins who can configure the platform can change this.</p>}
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
