// Renders one queued intent strictly with the shared catalogue, as the worker does (role owner, the app's address):
//   node tests/email_system/render.mjs <code>  < intent data (json)    prints the plain text, or ERROR: <reason>
import { renderEmail } from "../../web/supabase/functions/_shared/businessEmails.js";
let raw = "";
process.stdin.on("data", (c) => (raw += c)).on("end", () => {
  try {
    const data = { appUrl: "https://app.example.com", role: process.argv[3] ?? "owner", ...JSON.parse(raw) };
    const r = renderEmail(process.argv[2], data, { strict: true });
    process.stdout.write(`${r.subject}\n${r.text}\n`);
  } catch (e) { process.stdout.write(`ERROR: ${e.message}\n`); }
});
