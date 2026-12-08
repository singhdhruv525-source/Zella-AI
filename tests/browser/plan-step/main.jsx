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
import CreateBusinessWizard from "../../../web/src/CreateBusinessWizard.jsx";

loadBusinessFonts();
// the admin's own context: the Zella Voice theme applies while the signed in admin (.owner-app) is on the page;
// ?theme=classic shows the Classic look (the theme switch)
const query = new URLSearchParams(location.search);
document.documentElement.dataset.zellaTheme = query.get("theme") || "zella";
const BIZ = "00000000-0000-0000-0000-0000000000b1";

function Harness() {
  const [info, setInfo] = useState(null);
  const [error, setError] = useState("");
  const [refreshing, setRefreshing] = useState(false);
  const load = () => { setError(""); setRefreshing(true);
    loadPlanInfo(BIZ).then((i) => { setInfo(i); setRefreshing(false); }, (e) => { setError(e.message || "The plan didn't load."); setRefreshing(false); }); };
  useEffect(load, []);
  // test only: the check reads the plan again on demand, as a refresh from elsewhere in the page would
  useEffect(() => { window.__planReload = load; });
  return (
    // as in the admin: .owner-app is a row (sidebar, main); the step sits in the one main column
    <div className="owner-app" style={{ minHeight: "100vh", background: "var(--zella-bg)" }}><div style={{ flex: 1, minWidth: 0 }}>
      <header style={{ background: "var(--zella-card)", borderBottom: "1px solid var(--zella-border)", padding: "14px 16px", display: "flex", alignItems: "center", gap: 12 }}>
        <h1 style={{ font: "600 20px/1.2 var(--zella-display)", margin: 0 }}>Set up Test Pipe Pros</h1>
        <span style={{ color: "var(--zella-text-secondary)", fontSize: 13 }}>Step 9 of 11: Plan</span>
      </header>
      {/* the admin's own content area and its padding, as the wizard sits in it */}
      <main className="owner-content">
        <PlanStep businessId={BIZ} businessName="Test Pipe Pros" info={info} loadError={error} refreshing={refreshing} onReload={load}
          onSaved={() => { document.body.dataset.saved = "1"; }} onDirty={(d) => { document.body.dataset.dirty = d ? "1" : "0"; }}
          onContinue={(saved) => { document.body.dataset.continued = saved ? "saved" : "plain"; }} nextLabel="Add ons" billingHref="#billing" />
        <div style={{ marginTop: 16 }}><button type="button" className="owner-secondary-button" style={{ minHeight: 44 }}>Back</button></div>
      </main>
    </div></div>
  );
}
// ?wizard=1: the real Create Business wizard (header, step list, Save and exit) opened at the plan step
function InWizard() {
  return (
    <div className="owner-app"><main className="owner-main" style={{ flex: 1, minWidth: 0 }}>
      <div className="owner-content"><CreateBusinessWizard businessId={BIZ} startStep="plan" industries={[]} onClose={() => {}} /></div>
    </main></div>
  );
}
createRoot(document.getElementById("root")).render(<StrictMode>{query.get("wizard") ? <InWizard /> : <Harness />}</StrictMode>);
