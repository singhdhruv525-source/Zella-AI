// The popup the other Zella Voice owner gets (owner, 14 Dec 2026: "other owner should get the popup to approve"; mock-up
// /dev/mockups/number-popup). On any admin page, a request this owner may decide (a number order, a number move, a switch
// on) pops up: who asked, what, and Approve, Decline or Later. The person who asked never gets it: the server's
// can_decide says who may (AA1). Approve and Decline open the same confirm as AI and phone, Today (a reason and a
// recent authenticator code), and the server decides again (UX-3). Later keeps it quiet for this sign in; it stays in
// Today and the bell. Read from zella_aiphone_today when the page opens, every 2 minutes, and when the window regains focus.
import { useCallback, useEffect, useMemo, useState } from "react";
import { callOwnerFunction } from "../wizard/api";
import { supabase } from "../supabase";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { GuardConfirm } from "../ui/ConfirmPopup";
import { waitingCard } from "./aiPhone.js";
import { resultText } from "./aiphone/decideResult.js";
import { withOrderNumber } from "./aiphone/orderConfirm.js";
import { nextApproval } from "./approvalPopup.js";
import { useToast } from "./adminOps.jsx";

const EVERY_MS = 120_000;
const LATER_KEY = "zv-approvals-later";
// Later belongs to the admin who chose it: saved under their id, so another admin signing in on this tab starts clean
const laterKey = (uid) => `${LATER_KEY}:${uid}`;
const readLater = (uid) => {
  if (!uid) return [];
  try { const ids = JSON.parse(sessionStorage.getItem(laterKey(uid)) ?? "[]"); return Array.isArray(ids) ? ids : []; } catch { return []; }
};
const saveLater = (uid, ids) => { if (!uid) return; try { sessionStorage.setItem(laterKey(uid), JSON.stringify(ids)); } catch { /* a private window: Later lasts until reload */ } };

export default function ApprovalPopup({ me }) {
  const [toastNode, say] = useToast();
  const [items, setItems] = useState(null);
  const [readAt, setReadAt] = useState(0);
  const [uid, setUid] = useState(undefined);
  const [putOff, setPutOff] = useState({ uid: null, ids: [] });
  const [confirm, setConfirm] = useState(null);
  const [opening, setOpening] = useState(false);
  const [tick, setTick] = useState(0);

  // who is signed in, now and after any change; nothing pops up until it is known
  useEffect(() => {
    let live = true;
    const set = (id) => { if (live) setUid(id ?? null); };
    supabase.auth.getUser().then(({ data }) => set(data?.user?.id), () => set(null));
    const { data } = supabase.auth.onAuthStateChange((_event, session) => set(session?.user?.id));
    return () => { live = false; data?.subscription?.unsubscribe(); };
  }, []);
  const later = useMemo(() => [...new Set([...readLater(uid), ...(putOff.uid === uid ? putOff.ids : [])])], [uid, putOff]);

  useEffect(() => {
    let off = false;
    // a read that fails shows nothing new; the request is still on Today and the bell (never a false "nothing waiting")
    callOwnerFunction("aiphone_today").then((t) => { if (!off) { setItems(t?.waiting?.items ?? []); setReadAt(Date.parse(t?.as_of) || Date.now()); } }, () => {});
    return () => { off = true; };
  }, [tick]);
  useEffect(() => {
    const again = () => setTick((t) => t + 1);
    const id = setInterval(again, EVERY_MS);
    window.addEventListener("focus", again);
    return () => { clearInterval(id); window.removeEventListener("focus", again); };
  }, []);

  const item = nextApproval(items, later);
  const putOffItem = useCallback(() => {
    if (!item) return;
    const ids = [...later, item.id]; saveLater(uid, ids); setPutOff({ uid, ids });
  }, [item, later, uid]);
  if (uid === undefined) return toastNode;
  if (!item && !confirm) return toastNode;
  const card = item ? waitingCard(item, { me, now: readAt }) : null;

  // the confirm keeps the request it was opened for (a reread can't change it), and a decided one leaves at once
  const decide = async (c, approve, { reason, word }) => {
    const body = { id: c.id, approve, reason };
    if (c.decide === "live_switch_decide") body.confirm = word;
    if (c.decide === "number_order_decide") body.confirm = c.e164;
    const r = await callOwnerFunction(c.decide, body);
    say(resultText(c, approve, r));
    setItems((xs) => (xs ?? []).filter((x) => x?.id !== c.id));
    setConfirm(null); setTick((t) => t + 1);
  };
  // a number order is approved with its full number, read from the number orders list before the confirm opens
  const askApprove = async () => {
    setOpening(true);
    try { setConfirm({ approve: true, card: await withOrderNumber(card, callOwnerFunction) }); } catch (e) { say(e.message, "error"); } finally { setOpening(false); }
  };

  return (
    <>
      {toastNode}
      {card && <Dialog open={!confirm} onOpenChange={(open) => { if (!open && !opening) putOffItem(); }}>
        <DialogContent className="tw:max-h-[90vh] tw:overflow-y-auto" aria-describedby="approval-popup-why">
          <DialogHeader>
            <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
              <StatusBadge tone="warning">Needs your approval</StatusBadge>
              <span className="tw:text-sm tw:text-muted-foreground">{card.kindLabel}</span>
            </div>
            <DialogTitle>{card.title}</DialogTitle>
            <DialogDescription id="approval-popup-why">
              {card.asked} Only the other Zella Voice owner can approve this; the person who asked can't.
            </DialogDescription>
          </DialogHeader>
          {card.waitingLong && <p className="tw:m-0 tw:text-sm tw:text-[var(--zella-warning)]">{card.waitingLong}</p>}
          {card.kind === "number_order" && (
            <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Approving places the order at Telnyx. While number ordering is off, the server refuses it and nothing is bought.</p>
          )}
          <DialogFooter className="tw:gap-2 tw:sm:justify-between">
            <Button variant="ghost" disabled={opening} onClick={putOffItem}>Later</Button>
            <div className="tw:flex tw:flex-wrap tw:gap-2">
              <Button variant="outline" disabled={opening} onClick={() => setConfirm({ approve: false, card })}>Decline</Button>
              <Button disabled={opening} onClick={askApprove}>{opening ? "Checking…" : "Approve"}</Button>
            </div>
          </DialogFooter>
        </DialogContent>
      </Dialog>}
      {confirm && (
        <GuardConfirm tint="calm" icon={confirm.approve ? "task_alt" : "block"} title={confirm.approve ? `Approve: ${confirm.card.title}` : `Decline: ${confirm.card.title}`}
          tone={confirm.approve ? "" : "danger"} what={[["person", confirm.card.asked], confirm.card.e164 ? ["call", `The number: ${confirm.card.e164}`] : null]}
          word={confirm.approve ? confirm.card.word : ""} reasonRequired={!confirm.approve || confirm.card.decide === "number_move_decide"}
          reasonLabel={confirm.approve ? "Note" : "Why not"} confirmLabel={confirm.approve ? "Approve" : "Decline"}
          onClose={() => setConfirm(null)} onConfirm={(v) => decide(confirm.card, confirm.approve, v)} />
      )}
    </>
  );
}
