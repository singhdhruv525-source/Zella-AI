// Test only (tests/browser/location-confirm.cjs): mounts the real LocConfirm, the Locations confirmation pop-up, on the
// real ReasonConfirm, with its real call (zella_location_rename through locationsApi.js). The script answers that call.
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import "../../../web/src/index.css";
import "../../../web/src/styles/components.css";
import { LocConfirm } from "../../../web/src/business/LocationPopups.jsx";
import { api } from "../../../web/src/business/locationsApi.js";

function Check() {
  return (
    <LocConfirm title="Rename Bayview" button="Rename" terms={{ appointments: "appointments" }}
      onRun={(reason) => api.rename("00000000-0000-0000-0000-0000000000b2", "Bayview North", reason)}
      onDone={() => { document.body.dataset.done = "1"; }} onClose={() => {}} />
  );
}
createRoot(document.getElementById("root")).render(<StrictMode><Check /></StrictMode>);
