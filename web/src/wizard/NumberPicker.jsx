// Choosing the numbers for extra phone numbers (docs/admin/ADDONS_BACKEND.md, AD2): area code, then search
// (number_search), then choose one number for each extra number added. Nothing is bought here: each chosen number
// becomes a number request that someone else approves (owner decisions A1, R1). Needs telephony.manage; the server
// checks it again (TELEPHONY_MANAGE_REQUIRED).
import { useState } from "react";
import { callOwnerFunction } from "./api";
import { searchRows } from "./addonsRules.js";

export default function NumberPicker({ need, chosen, onChange, disabled = false }) {
  const [area, setArea] = useState("");
  const [found, setFound] = useState(null);
  const [say, setSay] = useState("");
  const [busy, setBusy] = useState(false);
  if (need <= 0) return null;
  async function search() {
    if (!/^\d{3}$/.test(area.trim())) { setSay("Enter a 3 digit area code."); return; }
    setBusy(true); setSay("Searching…");
    try {
      const r = await callOwnerFunction("number_search", { areaCode: area.trim() });
      const rows = searchRows(r);
      if (!rows) { setFound(null); setSay("The search didn't work. The server's answer had no list of numbers. Try again."); return; }
      setFound(rows); setSay(rows.length ? "" : "No numbers found for that area code.");
    } catch (e) {
      setFound(null); setSay(`The search didn't work. ${e?.message ?? ""}`.trim());
    } finally { setBusy(false); }
  }
  const left = need - chosen.length;
  return (
    <div className="po-card po-picker" role="group" aria-labelledby="po-pick-title">
      <h3 id="po-pick-title">Choose {need} {need === 1 ? "number" : "numbers"}</h3>
      <p className="po-muted po-mb">Becomes a number request. Someone else approves it before anything is bought.</p>
      <div className="po-codeline">
        <span className="po-inp"><input value={area} disabled={disabled} onChange={(e) => setArea(e.target.value)} inputMode="numeric" maxLength={3} aria-label="Area code" /></span>
        <button type="button" className="owner-secondary-button" onClick={search} disabled={busy || disabled}>Search</button>
      </div>
      {say && <p className="po-muted po-mt" role="status">{say}</p>}
      {chosen.length > 0 && (
        <ul className="po-does po-mt">
          {chosen.map((n) => <li key={n}><span>{n} <button type="button" className="po-link" disabled={disabled} onClick={() => onChange(chosen.filter((x) => x !== n))}>Remove</button></span></li>)}
        </ul>
      )}
      {found?.length > 0 && left > 0 && (
        <div className="po-rows po-mt">
          {found.filter((n) => !chosen.includes(n.e164)).slice(0, 10).map((n) => (
            <div key={n.e164} className="po-row">
              <span className="po-badge" aria-hidden="true">#</span>
              <span><b>{n.e164}</b><small>{n.region || "United States"}</small></span>
              <span className="po-st" />
              <button type="button" className="owner-secondary-button" disabled={disabled} onClick={() => onChange([...chosen, n.e164])}>Choose</button>
            </div>
          ))}
        </div>
      )}
      <p className={`po-mt ${left > 0 ? "po-error" : "po-muted"}`}>{left > 0 ? `${left} more to choose.` : "Every extra number has a number."}</p>
    </div>
  );
}
