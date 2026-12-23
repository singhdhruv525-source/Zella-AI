import { retryAppearanceSave, useAppearanceSave } from "./appearance";
import { usePath } from "./router";

// Shown anywhere in the admin dashboard or the CRM when a sidebar change made outside Settings (the sidebar's dock
// button) couldn't be saved to the account. The Appearance settings page shows its own message instead.
export function AppearanceSaveNotice() {
  const save = useAppearanceSave();
  const path = usePath();
  if (save.status !== "failed" || /\/appearance$/.test(path)) return null;
  return (
    <div className="zella-save-notice" role="alert">
      <span>Your sidebar changed on this device. We couldn't confirm it was saved to your account ({save.error}).</span>
      <button type="button" onClick={retryAppearanceSave}>Try again</button>
    </div>
  );
}
