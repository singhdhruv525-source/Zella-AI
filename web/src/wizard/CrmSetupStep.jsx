// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { CapabilitiesPanel } from "../settings/CapabilitiesPanel";
import { ModulesStep } from "./ModulesStep";
import { TerminologyStep } from "./TerminologyStep";

export function CrmSetupStep({ businessId, terminology, onTerminology, modules, onModules }) {
  const changed = Object.keys(terminology.overrides || {}).length;
  return (
    <>
      <div className="wiz-note">
        This business already has its industry's modules and words. Change them only if it works differently.
      </div>
      {businessId && (
        <details className="wiz-advanced" open>
          <summary><span>What this business does</span><small>Bookings, check ins, dispatch, classes, orders, money, access codes</small></summary>
          {/* Saved straight away (zella_set_capability, audited). Starts from the industry; never deletes records. */}
          <CapabilitiesPanel w={{ id: businessId, role: "admin" }} />
        </details>
      )}
      <details className="wiz-advanced">
        <summary><span>Modules</span><small>{modules.filter((m) => m.enabled).length} of {modules.length} switched on</small></summary>
        <ModulesStep modules={modules} onChange={onModules} />
      </details>
      <details className="wiz-advanced">
        <summary><span>Words used in the CRM</span><small>{changed ? `${changed} changed from the industry's` : "Industry defaults"}</small></summary>
        <TerminologyStep value={terminology} onChange={onTerminology} />
      </details>
    </>
  );
}

// ---------------------------------------------------------------------------
// Spam protection (part of Phone and integrations): only the channels this business has
// ---------------------------------------------------------------------------
