import { Icon, Modal } from "../BusinessUI";

// Parts of the CRM shell: the menu's loading and error state, and the test call. The menu itself is the kit's sidebar
// (components/zv/AppShell.jsx) with the items of buildNavigation (navConfig.js); the header is CrmHeader.jsx.

// Shown while a business's configuration loads, or when it couldn't be loaded.
export function SidebarState({ status, error, onRetry }) {
  if (status === "loading") {
    return (
      <div className="ba-nav-skeleton" role="status" aria-busy="true" aria-label="Loading menu">
        {Array.from({ length: 8 }, (_, n) => <span key={n} style={{ width: `${55 + ((n * 17) % 35)}%` }} />)}
      </div>
    );
  }
  return (
    <div className="ba-nav-error" role="alert">
      <strong>Menu couldn't load</strong>
      <span>This business's settings didn't load{error ? ` (${error})` : ""}. Nothing is shown until they do.</span>
      <button type="button" className="ba-btn sm" onClick={onRetry}><Icon name="refresh" size="sm" />Try again</button>
    </div>
  );
}

// Test AI Voice: a real call to the business's own Zella Voice number. There is no in-browser call yet, so nothing here
// pretends to place one.
export function TestVoiceModal({ workspace, phone, agent, onClose, onGo }) {
  const name = workspace.receptionist?.name ?? "your AI receptionist";
  return (
    <Modal title="Test your AI receptionist" description={`Hear ${name} the way your callers do.`} onClose={onClose}
      footer={<>
        <button type="button" className="ba-btn" onClick={() => { onClose(); onGo("settings/receptionist/testing"); }}>Testing checklist</button>
        {phone && <a className="ba-btn primary" href={`tel:${phone}`}><Icon name="call" size="sm" />Call {phone}</a>}
      </>}>
      <div className="ba-modal-body">
        {phone ? (
          <>
            <p className="ba-note">Call your Zella Voice number from your own phone: <strong>{phone}</strong></p>
            {!agent.live && <div className="ba-banner">The AI receptionist isn't live yet, so the call may not be answered by Zella Voice.</div>}
            <ul className="ba-test-list">
              <li>Ask for your opening hours.</li>
              <li>Book a time, then check it appears in your Calendar.</li>
              <li>Ask to speak to a person.</li>
              <li>Ask something it shouldn't know, and check it says so.</li>
            </ul>
            <p className="ba-muted">Test calls are real calls: they appear in Calls and count toward your AI minutes.</p>
          </>
        ) : (
          <p className="ba-note">No Zella Voice phone number is connected to this business yet. The Zella Voice team connects it; once it's live you can call it from here.</p>
        )}
      </div>
    </Modal>
  );
}
