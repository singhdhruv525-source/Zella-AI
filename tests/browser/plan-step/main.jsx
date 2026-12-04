// Test only (tests/browser/plan-step.cjs): mounts the real Plan and pricing step (web/src/PlanStep.jsx) with its real
// calls (zella_admin_plan_get, zella_plan_evaluate, zella_admin_plan_save, the discount's edge function). The script
// answers every call; nothing reaches a real project. A plain frame stands in for the wizard's header and Back button.
import { StrictMode, useEffect, useState } from "react";
import { createRoot } from "react-dom/client";
import "../../../web/src/index.css";
import "../../../web/src/styles/components.css";
import "../../../web/src/styles/zella-theme.css";
import "../../../web/src/BusinessApp.css";
import "../../../web/src/OwnerDashboard.css";
import "../../../web/src/CreateBusinessWizard.css";
import { loadBusinessFonts } from "../../../web/src/BusinessUI.jsx";
import PlanStep, { loadPlanInfo } from "../../../web/src/PlanStep.jsx";

loadBusinessFonts();
// the admin's own context: the Zella Voice theme applies while the signed in admin (.owner-app) is on the page;
// ?theme=classic shows the Classic look (the theme switch)
const query = new URLSearchParams(location.search);
document.documentElement.dataset.zellaTheme = query.get("theme") || "zella";
const BIZ = "00000000-0000-0000-0000-0000000000b1";

function Harness() {
  const [info, setInfo] = useState(null);
  const [error, setError] = useState("");
  const load = () => { setError(""); loadPlanInfo(BIZ).then(setInfo, (e) => setError(e.message || "The plan didn't load.")); };
  useEffect(load, []);
  return (
    <div className="owner-app" style={{ minHeight: "100vh", background: "var(--zella-bg)" }}>
      <header style={{ background: "var(--zella-card)", borderBottom: "1px solid var(--zella-border)", padding: "14px 16px", display: "flex", alignItems: "center", gap: 12 }}>
        <h1 style={{ font: "600 20px/1.2 var(--zella-display)", margin: 0 }}>Set up Test Pipe Pros</h1>
        <span style={{ color: "var(--zella-text-secondary)", fontSize: 13 }}>Step 9 of 11: Plan</span>
      </header>
      <main style={{ maxWidth: 1280, margin: "0 auto", padding: "24px 16px" }}>
        <PlanStep businessId={BIZ} businessName="Test Pipe Pros" info={info} loadError={error} onReload={load}
          onSaved={() => { document.body.dataset.saved = "1"; }} onDirty={(d) => { document.body.dataset.dirty = d ? "1" : "0"; }}
          onContinue={(saved) => { document.body.dataset.continued = saved ? "saved" : "plain"; }} nextLabel="Add ons" billingHref="#billing" />
        <div style={{ marginTop: 16 }}><button type="button" className="ps-btn" style={{ minHeight: 44, padding: "0 20px", borderRadius: 999, border: "1px solid var(--zella-border-strong)", background: "var(--zella-card)", font: "600 14px var(--zella-font)" }}>Back</button></div>
      </main>
    </div>
  );
}
createRoot(document.getElementById("root")).render(<StrictMode><Harness /></StrictMode>);
