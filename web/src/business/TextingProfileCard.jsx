// Phone tab: the business's own Telnyx messaging profile (owner, 14 Dec 2026). Made from here by an admin with
// telephony.manage; the server checks the permission, the Telnyx key and the number orders switch again (UX-3).
import { useCallback, useEffect, useRef, useState } from "react";
import { callOwnerFunction } from "../wizard/api";
import { Btn, Card, Pill } from "./shared";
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
  if (p === undefined) return <Card title="Texting"><p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Checking the texting profile…</p></Card>;
  const v = textingProfileView(p, { manage, now: readAt, business });
  async function make() {
    setSaid("");
    const attach = v.action === "Put numbers on the profile";
    // busy until the profile is read again, so the old status's button can't be pressed a second time meanwhile
    const out = await actThenRead(() => callOwnerFunction(attach ? "messaging_numbers_attach" : "messaging_profile_create", { businessId }), read,
      (on) => setBusy(on ? (attach ? "attach" : "make") : false));   // which action, for the busy word
    setSaid(out.error ? failedText(out.error) : doneText(out.result, attach));
  }
  return (
    <Card title="Texting" description="This business's own messaging profile at Telnyx."
      action={v.action && <Btn onClick={make} disabled={busy}>{busy ? (busy === "attach" ? "Putting numbers on…" : "Making…") : v.action}</Btn>}>
      <p className="tw:m-0"><Pill tone={v.tone}>{v.word}</Pill></p>
      <p className="tw:m-0 tw:mt-2 tw:text-sm tw:text-muted-foreground">{v.detail}</p>
      {v.numbers && <p className="tw:m-0 tw:mt-2 tw:text-sm">{v.numbers}</p>}
      {v.blocked && <p className="tw:m-0 tw:mt-2 tw:text-sm tw:text-muted-foreground">{v.blocked}</p>}
      {v.refresh && <Btn className="tw:mt-2" onClick={() => { setP(undefined); setTick((t) => t + 1); }}>Check again</Btn>}
      {v.retry && <Btn className="tw:mt-2" onClick={() => { setP(undefined); setTick((t) => t + 1); }}>Try again</Btn>}
      {said && <p className="tw:m-0 tw:mt-2 tw:text-sm tw:text-muted-foreground" role="status">{said}</p>}
    </Card>
  );
}
