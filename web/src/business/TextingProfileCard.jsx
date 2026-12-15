// Phone tab: the business's own Telnyx messaging profile (owner, 14 Dec 2026). Made from here by an admin with
// telephony.manage; the server checks the permission, the Telnyx key and the number orders switch again (UX-3).
import { useEffect, useState } from "react";
import { callOwnerFunction } from "../wizard/api";
import { Pill } from "../OwnerOverview";
import { Card } from "./shared";
import { failedText, textingProfileView } from "./textingProfile.js";

export default function TextingProfileCard({ businessId, manage }) {
  const [p, setP] = useState(undefined);
  const [readAt, setReadAt] = useState(0);
  const [tick, setTick] = useState(0);
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState("");
  useEffect(() => {
    let off = false;
    callOwnerFunction("messaging_profile_get", { businessId }).then((r) => { if (!off) { setP(r); setReadAt(Date.now()); } }, () => { if (!off) setP(null); });
    return () => { off = true; };
  }, [businessId, tick]);
  if (p === undefined) return <Card title="Texting"><p className="op-muted" role="status">Checking the texting profile…</p></Card>;
  const v = textingProfileView(p, { manage, now: readAt });
  async function make() {
    setBusy(true); setSaid("");
    try {
      const attach = v.action === "Put numbers on the profile";
      const r = await callOwnerFunction(attach ? "messaging_numbers_attach" : "messaging_profile_create", { businessId });
      const missing = [...(r?.numbers_not_found ?? []), ...(r?.numbers_refused ?? []), ...(r?.numbers_unchecked ?? [])];
      setSaid(r?.numbers_error ? r.numbers_error
        : missing.length ? `${attach ? "Done" : "Made"}, but ${missing.length === 1 ? "1 number wasn't" : `${missing.length} numbers weren't`} put on it at Telnyx. Try again, or check the number at Telnyx.`
        : attach ? "Done. Its numbers are on the profile." : r?.status === "ready" ? "Made. Its messaging profile is ready." : "Not made. The reason is shown above.");
    } catch (e) { setSaid(failedText(e)); }
    finally { setBusy(false); setTick((t) => t + 1); }
  }
  return (
    <Card title="Texting" description="This business's own messaging profile at Telnyx."
      action={v.action && <button type="button" className="owner-secondary-button op-small" onClick={make} disabled={busy}>{busy ? "Making…" : v.action}</button>}>
      <p><Pill tone={v.tone}>{v.word}</Pill></p>
      <p className="op-muted">{v.detail}</p>
      {v.numbers && <p>{v.numbers}</p>}
      {v.refresh && <button type="button" className="owner-secondary-button op-small" onClick={() => { setP(undefined); setTick((t) => t + 1); }}>Check again</button>}
      {v.retry && <button type="button" className="owner-secondary-button op-small" onClick={() => { setP(undefined); setTick((t) => t + 1); }}>Try again</button>}
      {said && <p className="op-muted" role="status">{said}</p>}
    </Card>
  );
}
