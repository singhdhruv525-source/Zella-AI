// The popup the other Zella Voice owner gets (owner, 14 Dec 2026: "other owner should get the popup to approve"; mock-up
// /dev/mockups/number-popup). On any admin page, a request this owner may decide (a number order, a number move, a switch
// on) pops up: who asked, what, and Approve, Decline or Later. The person who asked never gets it: the server's
// can_decide says who may (AA1). Approve and Decline open the same confirm as AI and phone, Today (a reason and a
// recent authenticator code), and the server decides again (UX-3). Later keeps it quiet for this sign in; it stays in
// Today and the bell. Read from zella_aiphone_today when the page opens, every 2 minutes, and when the window regains focus.
import { useCallback, useEffect, useState } from "react";
import { callOwnerFunction } from "../wizard/api";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { GuardConfirm } from "../ui/ConfirmPopup";
import { waitingCard } from "./aiPhone.js";
import { resultText } from "./aiphone/decideResult.js";
import { nextApproval } from "./approvalPopup.js";
import { useToast } from "./adminOps.jsx";

const EVERY_MS = 120_000;
const LATER_KEY = "zv-approvals-later";
const readLater = () => { try { return JSON.parse(sessionStorage.getItem(LATER_KEY) ?? "[]"); } catch { return []; } };
const saveLater = (ids) => { try { sessionStorage.setItem(LATER_KEY, JSON.stringify(ids)); } catch { /* a private window: Later lasts until reload */ } };

export default function ApprovalPopup({ me }) {
  const [toastNode, say] = useToast();
  const [items, setItems] = useState(null);
  const [readAt, setReadAt] = useState(0);
  const [later, setLater] = useState(readLater);
  const [confirm, setConfirm] = useState(null);
  const [tick, setTick] = useState(0);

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
  const putOff = useCallback(() => {
    if (!item) return;
    const ids = [...later, item.id]; setLater(ids); saveLater(ids);
  }, [item, later]);
  if (!item) return toastNode;
  const card = waitingCard(item, { me, now: readAt });

  const decide = async (approve, { reason, word }) => {
    const body = { id: card.id, approve, reason };
    if (card.decide === "live_switch_decide") body.confirm = word;
    const r = await callOwnerFunction(card.decide, body);
    say(resultText(card, approve, r));
    setConfirm(null); setTick((t) => t + 1);
  };

  return (
    <>
      {toastNode}
      <Dialog open={!confirm} onOpenChange={(open) => { if (!open) putOff(); }}>
        <DialogContent aria-describedby="approval-popup-why">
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
            <Button variant="ghost" onClick={putOff}>Later</Button>
            <div className="tw:flex tw:flex-wrap tw:gap-2">
              <Button variant="outline" onClick={() => setConfirm({ approve: false })}>Decline</Button>
              <Button onClick={() => setConfirm({ approve: true })}>Approve</Button>
            </div>
          </DialogFooter>
        </DialogContent>
      </Dialog>
      {confirm && (
        <GuardConfirm tint="calm" icon={confirm.approve ? "task_alt" : "block"} title={confirm.approve ? `Approve: ${card.title}` : `Decline: ${card.title}`}
          tone={confirm.approve ? "" : "danger"} what={[["person", card.asked]]}
          word={confirm.approve ? card.word : ""} reasonRequired={!confirm.approve || card.decide === "number_move_decide"}
          reasonLabel={confirm.approve ? "Note" : "Why not"} confirmLabel={confirm.approve ? "Approve" : "Decline"}
          onClose={() => setConfirm(null)} onConfirm={(v) => decide(confirm.approve, v)} />
      )}
    </>
  );
}
