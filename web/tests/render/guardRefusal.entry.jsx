// Rendered in headless Chrome by web/tests/guardRefusalRender.test.mjs: the admin routing dialog's path (GuardConfirm,
// rpc("zella_admin_routing_save")) with the server's answer stubbed, filled in and submitted as a person would. Each
// case's alert text goes into <pre id="out"> as JSON.
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { GuardConfirm } from "../../src/ui/ConfirmPopup.jsx";
import { rpc } from "../../src/admin/adminOps.jsx";
import { RoutingDialog } from "../../src/admin/aiphone/ReceptionistsView.jsx";

const CASES = [
  ["known code, 400", { error: { message: "FALLBACK_NEEDS_NUMBER" }, status: 400 }],
  ["known code, no status", { error: { message: "FALLBACK_LOOPS" }, status: 0 }],
  ["known code, 500", { error: { message: "INVALID_FALLBACK_NUMBER" }, status: 500 }],
  ["unknown code, 400", { error: { message: "SOMETHING_NEW" }, status: 400 }],
  ["lost answer", { error: { message: "Failed to fetch" }, status: 0 }],
  // the server's own words already say what happened (NOT_RETRYABLE carries them): no second outcome after them
  // raw text with no code of the server's: whatever it says, nothing proves what happened, so the note stays
  ["raw text, 500", { error: { message: "Upstream said: Nothing was saved, probably." }, status: 500 }],
  ["words with their own outcome, 500", { error: { message: "NOT_RETRYABLE: Nothing was saved: this run already finished." }, status: 500 }],
];
const tick = () => new Promise((r) => setTimeout(r, 20));
const setValue = (el, v) => {
  Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el), "value").set.call(el, v);
  el.dispatchEvent(new Event("input", { bubbles: true }));
};
async function run() {
  const out = {};
  for (const [name, answer] of CASES) {
    globalThis.__answer = answer;
    const host = document.createElement("div"); document.body.append(host);
    const root = createRoot(host);
    // the real routing dialog (ReceptionistsView.jsx, "Edit transfers") for the call routing refusals; the same
    // GuardConfirm path with its own call for the rest
    const routing = /^(known code|raw text|words with)/.test(name) || name === "lost answer";
    flushSync(() => root.render(routing
      ? <RoutingDialog rt={{ transfer_enabled: true, transfer_number: "+12125550123", fallback_number: "+12125550124" }} businessId="b" onClose={() => {}} done={() => {}} />
      : <GuardConfirm title="Edit transfers" confirmLabel="Save" onClose={() => {}}
        onConfirm={async ({ reason }) => { await rpc("zella_admin_routing_save", { p_business_id: "b", p_rules: {}, p_reason: reason }); }} />));
    await tick();
    const reason = document.querySelector("textarea") ?? document.querySelector("input:not([type=hidden])");   // the reason box (a textarea in GuardConfirm)
    setValue(reason, "Owner asked for this");
    await tick();
    const save = [...document.querySelectorAll("button")].find((b) => b.textContent.trim() === "Save");
    save.click();
    let alert = null;
    for (let i = 0; i < 100 && !alert; i++) { await tick(); alert = document.querySelector("[role=alert]"); }
    out[name] = alert ? alert.textContent : "(no alert)";
    root.unmount(); host.remove();
  }
  const pre = document.createElement("pre"); pre.id = "out"; pre.textContent = JSON.stringify(out); document.body.append(pre);
}
run().catch((e) => { const pre = document.createElement("pre"); pre.id = "out"; pre.textContent = JSON.stringify({ crash: String(e?.stack ?? e) }); document.body.append(pre); });
