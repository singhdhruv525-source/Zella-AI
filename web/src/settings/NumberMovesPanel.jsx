import { useState } from "react";
import { supabase } from "../supabase";
import { formatPhone } from "../lib/format.js";
import { Banner, Card, Confirm, Loading, Pill, useAsync, when } from "./SettingsKit";
import { canStopMove, moveLoadProblem, moveStage, stopError, stoppedMessage } from "../numberMoves.js";

// Settings > Phone system > Phone numbers: a move of this business's own number to another Zella Voice account (AA14),
// with "Stop the move" for owners and admins until Zella Voice completes it (M8, owner decision D-93). The database
// decides who may stop it and when (zella_business_number_move_stop) and never names the receiving business (TEN-8).
// Shown only to owners and admins (§27); nothing is shown while there is no open move.
// Phone layout (D-82): what happens and when as short steps, then one full width action, studied from UXKIN
// references Napper "Manage a subscription" (j_ayoyDk5Uvrdj: a dated timeline with "cancel anytime before") and TikTok
// "Turning off 2-step verification" (j_ghspZDcPJ_4S: the confirm says the consequence). Patterns only, nothing copied.

async function loadMoves(businessId) {
  const { data, error } = await supabase.rpc("zella_business_number_moves", { p_business: businessId });
  if (error) throw new Error(moveLoadProblem(error).text);
  if (!Array.isArray(data)) throw new Error(moveLoadProblem(null).text);
  return data;
}

export default function NumberMovesPanel({ w }) {
  const may = canStopMove(w.role);
  const state = useAsync(() => (may ? loadMoves(w.id) : Promise.resolve([])), [w.id, may]);
  const [stopping, setStopping] = useState(null);
  const [done, setDone] = useState("");
  if (!may) return null;
  const moves = state.data ?? [];
  // a confirmed stop stays said even when the refresh after it fails (UX-2)
  if (state.error) return <>{done && <Banner tone="success">{done}</Banner>}<Banner tone="error">{state.error} <button type="button" className="zs-link" onClick={() => { setDone(""); state.reload(); }}>Try again</button></Banner></>;
  if (state.loading && !state.data) return <Loading />;
  if (!moves.length) return done ? <Banner tone="success">{done}</Banner> : null;
  return (
    <>
      {done && <Banner tone="success">{done}</Banner>}
      {moves.map((m) => {
        const stage = moveStage(m);
        return (
          <Card key={m.id} title={`${formatPhone(m.number)} is set to move to another Zella Voice account`}
            sub="It stays yours until Zella Voice completes the move. You can stop it until then.">
            <div className="zs-move">
              <Pill tone="warning">{stage.label}</Pill>
              <ol className="zs-move-steps">
                <li><strong>Consent recorded</strong><span>{when(m.consent_at)}{m.consent_note ? `. ${m.consent_note}` : ". Ask Zella Voice support for the details."}</span></li>
                {m.status === "approved"
                  ? <li><strong>Approved, 24 hour hold</strong><span>{stage.label === "Approved: on hold" ? `Can't move before ${when(m.hold_until)}` : `The hold ended ${when(m.hold_until)}`}</span></li>
                  : <li><strong>Waiting for approval</strong><span>A Zella Voice owner has to approve it. A 24 hour hold follows.</span></li>}
                <li><strong>Moves when Zella Voice completes it</strong><span>Calls to this number then go to the other account.</span></li>
              </ol>
              <button type="button" className="zs-btn danger zs-move-action" onClick={() => { setDone(""); setStopping(m); }}>Stop the move</button>
            </div>
          </Card>
        );
      })}
      {stopping && (
        <Confirm danger title={`Stop the move of ${formatPhone(stopping.number)}?`} confirmLabel="Stop the move" onClose={() => setStopping(null)}
          onConfirm={async () => {
            const { data, error } = await supabase.rpc("zella_business_number_move_stop", { p_move: stopping.id, p_reason: null });
            if (error) throw new Error(stopError(error));
            setDone(stoppedMessage(data));
            state.reload();
          }}>
          <p>The number stays with your business and keeps answering as it does now. Zella Voice will contact you. Moving it later needs your consent again.</p>
        </Confirm>
      )}
    </>
  );
}
