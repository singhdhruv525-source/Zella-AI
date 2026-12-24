// Rendered in headless Chrome by web/tests/settingsPage.test.mjs: Settings' three shared save controls, open and ready to save, then the payment stop begins. For each: its button off
// before, off after, and how often it saved when it was pressed, and its form sent, all the same.
import { useState } from "react";
import { createRoot } from "react-dom/client";
import { flushSync } from "react-dom";
import { PaymentStopped } from "../../src/paymentStopContext.js";
import { useForm } from "../../src/settings/SettingsKit.jsx";
import { Box, Confirm, FormPanel } from "../../src/settings/crm/parts.jsx";

let saves = 0; const work = async () => { saves += 1; return "Saved"; }, no = () => {}, tick = (ms = 60) => new Promise((done) => setTimeout(done, ms));
function CardCase() { const form = useForm({ a: 1 }); useState(() => setTimeout(() => form.setValues({ a: 2 }), 0)); return <Box title="Card" form={form} onSave={work}>x</Box>; }
const CASES = { card: [<CardCase key="a" />, "Save changes"], panel: [<FormPanel key="b" id="f" title="Panel" verb="Save" work={work} onClose={no} onDone={no}>x</FormPanel>, "Save"], confirm: [<Confirm key="c" title="Sure?" verb="Remove" work={work} onClose={no} onDone={no}>x</Confirm>, "Remove"] };
async function run() {
  const out = { says: [] };
  for (const [name, [what, verb]] of Object.entries(CASES)) {
    const host = document.createElement("div"); document.body.append(host); const root = createRoot(host), show = (on) => flushSync(() => root.render(<PaymentStopped.Provider value={on}>{what}</PaymentStopped.Provider>)), button = () => [...document.querySelectorAll("button")].filter((b) => b.textContent.trim() === verb).pop();
    show(false); await tick(250); const before = button().disabled; show(true); await tick(); saves = 0; const after = button().disabled; button().click(); document.querySelector("form")?.requestSubmit(); await tick();
    out[name] = [before, after, saves]; if (name !== "card") out.says.push(document.querySelector("[role=dialog] [role=alert], [role=alertdialog] [role=alert]")?.textContent ?? ""); root.unmount(); host.remove(); await tick(200);
  }
  const pre = document.createElement("pre"); pre.id = "out"; pre.textContent = JSON.stringify(out); document.body.append(pre);
}
run().catch((e) => { const pre = document.createElement("pre"); pre.id = "out"; pre.textContent = JSON.stringify({ crash: String(e?.stack ?? e) }); document.body.append(pre); });
