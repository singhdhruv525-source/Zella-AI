// How to turn on call forwarding (owner, 14 Dec 2026: "build the forwarding panel phone company and everything"): pick
// their phone company and the exact code shows, from the business's own Zella Voice number and when calls forward.
// The codes are each phone company's own (forwardingCodes.js). The phone company choice isn't saved: it only picks
// which codes to show. Forwarding is proven only by a test call to their number (step 4).
import { useState } from "react";
import { formatPhone } from "../lib/format.js";
import { CARRIERS, forwardingPlan, testStepWords } from "./forwardingCodes.js";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";

function Code({ code }) {
  const [copied, setCopied] = useState(false);
  const copy = () => navigator.clipboard?.writeText(code).then(() => { setCopied(true); setTimeout(() => setCopied(false), 2000); }, () => {});
  return (
    <span className="fwd-code">
      <code>{code}</code>
      <button type="button" className="owner-secondary-button fwd-copy" onClick={copy} aria-label={`Copy ${code}`}>{copied ? "Copied" : "Copy"}</button>
    </span>
  );
}

export default function ForwardingGuide({ e164 = "", when = "always", theirNumber = "" }) {
  const [carrier, setCarrier] = useState("");   // none until the owner says which: never another company's codes
  const plan = forwardingPlan(carrier, when, e164);
  const zv = formatPhone(e164);
  return (
    <div className="fwd">
      <label className="owner-field fwd-carrier">
        <span>Their phone company</span>
        <NativeSelect value={carrier} onChange={(e) => setCarrier(e.target.value)}>
          <NativeSelectOption value="">Choose…</NativeSelectOption>
          {CARRIERS.map(([k, label]) => <NativeSelectOption key={k} value={k}>{label}</NativeSelectOption>)}
        </NativeSelect>
      </label>
      <ol className="fwd-steps">
        <li>
          <strong>{plan.waiting ? "Wait for the Zella Voice number" : "Zella Voice number"}</strong>
          <span>{plan.waiting ? "The code shows here once the Zella Voice number is bought." : `${zv} is this business's Zella Voice number.`}</span>
        </li>
        <li>
          {/* before the number is bought the step says when its code comes, never "Turn on forwarding" beside "Not yet" (CodeAnt on #832) */}
          <strong>{plan.waiting ? "Forwarding comes next" : plan.dial.length ? `On ${theirNumber ? formatPhone(theirNumber) : "the business phone"}, dial` : "Turn on forwarding"}</strong>
          {plan.waiting ? <span>The code to dial on {theirNumber ? formatPhone(theirNumber) : "the business phone"} shows here once the Zella Voice number is bought.</span>
            : plan.dial.length ? <span className="fwd-codes">{plan.dial.map((c) => <Code key={c} code={c} />)}<span>Wait for the confirmation tone, then hang up.</span></span>
            : <span>{plan.ask}</span>}
        </li>
        <li>
          <strong>Test it</strong>
          <span>{testStepWords(plan, theirNumber ? formatPhone(theirNumber) : "")}</span>
        </li>
        {plan.stop.length > 0 && (
          <li>
            <strong>To stop forwarding, dial</strong>
            <span className="fwd-codes">{plan.stop.map((c) => <Code key={c} code={c} />)}</span>
          </li>
        )}
      </ol>
      {plan.note && <p className="op-muted">{plan.note}</p>}
      <p className="op-muted">Codes from each phone company's own help page. Business lines and landlines can differ: if a code doesn't work, ask the phone company.</p>
    </div>
  );
}
