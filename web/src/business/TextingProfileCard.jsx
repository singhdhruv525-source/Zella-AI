// Phone tab: the business's own Telnyx messaging profile (owner, 14 Dec 2026). Made from here by an admin with
// telephony.manage; the server checks the permission, the Telnyx key and the number orders switch again (UX-3).
import { useCallback, useEffect, useRef, useState } from "react";
import { callOwnerFunction } from "../wizard/api";
import { Button } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Section } from "./kit";
import { actThenRead, doneText, failedText, textingProfileView } from "./textingProfile.js";

export default function TextingProfileCard({ businessId, manage, business }) {
  const [p, setP] = useState(undefined);
  const [readAt, setReadAt] = useState(0);
  const [tick, setTick] = useState(0);
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState("");
  // the read of this business's profile; an answer for another business, or after the card is gone, is dropped
  const current = useRef(null);
  const read = useCallback(async () => {
    const asked = businessId;
    try {
      const r = await callOwnerFunction("messaging_profile_get", { businessId: asked });
      if (current.current === asked) { setP(r); setReadAt(Date.now()); }
    } catch { if (current.current === asked) setP(null); }
  }, [businessId]);
  useEffect(() => { current.current = businessId; return () => { current.current = null; }; }, [businessId]);
  useEffect(() => { read(); }, [read, tick]);
  if (p === undefined) return <Section title="Texting"><p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Checking the texting profile…</p></Section>;
  const v = textingProfileView(p, { manage, now: readAt, business });
  async function make() {
    setSaid("");
    const attach = v.action === "Put numbers on the profile";
    // busy until the profile is read again, so the old status's button can't be pressed a second time meanwhile
    const out = await actThenRead(() => callOwnerFunction(attach ? "messaging_numbers_attach" : "messaging_profile_create", { businessId }), read,
      (on) => setBusy(on ? (attach ? "attach" : "make") : false));   // which action, for the busy word
    setSaid(out.error ? failedText(out.error) : doneText(out.result, attach));
  }
  const muted = "tw:m-0 tw:text-sm tw:text-muted-foreground";
  const again = () => { setP(undefined); setTick((t) => t + 1); };
  return (
    <Section title="Texting" description="This business's own messaging profile at Telnyx."
      action={v.action && <Button type="button" variant="outline" size="sm" onClick={make} disabled={busy}>{busy ? (busy === "attach" ? "Putting numbers on…" : "Making…") : v.action}</Button>}>
      <div className="tw:flex tw:flex-col tw:items-start tw:gap-2">
        <StatusBadge tone={v.tone}>{v.word}</StatusBadge>
        {v.detail && <p className={muted}>{v.detail}</p>}
        {v.numbers && <p className="tw:m-0 tw:text-sm tw:text-foreground">{v.numbers}</p>}
        {v.blocked && <p className={muted}>{v.blocked}</p>}
        {v.refresh && <Button type="button" variant="outline" size="sm" onClick={again}>Check again</Button>}
        {v.retry && <Button type="button" variant="outline" size="sm" onClick={again}>Try again</Button>}
        {said && <p className={muted} role="status">{said}</p>}
      </div>
    </Section>
  );
}
