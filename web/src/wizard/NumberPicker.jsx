// Choosing the numbers for extra phone numbers (docs/admin/ADDONS_BACKEND.md, AD2): area code, then search
// (number_search), then choose one number for each extra number added. Nothing is bought here: each chosen number
// becomes a number request that someone else approves (owner decisions A1, R1). Needs telephony.manage; the server
// checks it again (TELEPHONY_MANAGE_REQUIRED).
import { useState } from "react";
import { callOwnerFunction } from "./api";
import { searchRows } from "./addonsRules.js";
import { phoneShown } from "./teamStep.js";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";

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
  // kit parts (owner, 16 Dec 2026, the Add ons step's layout A); numbers are shown the US way, (512) 555 0100
  return (
    <div className="tw:mb-3 tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:p-4" role="group" aria-labelledby="po-pick-title">
      <div>
        <h4 id="po-pick-title" className="tw:m-0 tw:text-sm tw:font-semibold">Choose {need} {need === 1 ? "number" : "numbers"}</h4>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Becomes a number request. Someone else approves it before anything is bought.</p>
      </div>
      <div className="tw:flex tw:gap-2">
        <Input value={area} disabled={disabled} onChange={(e) => setArea(e.target.value)} inputMode="numeric" maxLength={3} aria-label="Area code" placeholder="Area code" className="tw:w-32" />
        <Button type="button" variant="outline" onClick={search} disabled={busy || disabled}>Search</Button>
      </div>
      {say && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">{say}</p>}
      {chosen.length > 0 && (
        <ItemGroup className="tw:gap-0">
          {chosen.map((n) => (
            <Item key={n} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:last:border-b-0">
              <ItemContent><ItemTitle>{phoneShown(n)}</ItemTitle><ItemDescription>Chosen</ItemDescription></ItemContent>
              <ItemActions><Button type="button" variant="ghost" size="sm" disabled={disabled} onClick={() => onChange(chosen.filter((x) => x !== n))}>Remove</Button></ItemActions>
            </Item>
          ))}
        </ItemGroup>
      )}
      {found?.length > 0 && left > 0 && (
        <ItemGroup className="tw:gap-0">
          {found.filter((n) => !chosen.includes(n.e164)).slice(0, 10).map((n) => (
            <Item key={n.e164} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:last:border-b-0">
              <ItemContent><ItemTitle>{phoneShown(n.e164)}</ItemTitle><ItemDescription>{n.region || "United States"}</ItemDescription></ItemContent>
              <ItemActions><Button type="button" variant="outline" size="sm" disabled={disabled} onClick={() => onChange([...chosen, n.e164])}>Choose</Button></ItemActions>
            </Item>
          ))}
        </ItemGroup>
      )}
      <p className={`tw:m-0 tw:text-sm ${left > 0 ? "tw:text-destructive" : "tw:text-muted-foreground"}`}>{left > 0 ? `${left} more to choose.` : "Every extra number has a number."}</p>
    </div>
  );
}
