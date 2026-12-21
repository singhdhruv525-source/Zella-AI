// "Zella Voice filled in some steps for you" (D-348; the owner approved the mock-up, KitSignupDrafts
// chat-customer-filled): when the Zella Voice team filled in steps of a signup, the business sees a banner on every
// step listing them, marked "Filled in by Zella Voice", with Go there and Looks right. Submit waits until each one is
// checked (the server refuses CONFIRM_ZELLA_VOICE_STEPS). The marks come from zella_signup_draft_marks; nothing here
// shows who on the team filled them in.
import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { markRows, signupError } from "./signupModel";
import { confirmDraftMark, draftMarks } from "./signupApi";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const Marks = createContext({ rows: [], confirm: null, go: null, error: "" });

// enabled: signed in with an open signup that isn't in review; go: the signup's page changer
export function TeamMarksProvider({ enabled, go, children }) {
  const [marks, setMarks] = useState({});
  const [error, setError] = useState("");
  useEffect(() => {
    if (!enabled) { setMarks({}); return undefined; }
    let live = true;
    draftMarks().then((r) => { if (live) setMarks(r?.marks ?? {}); }, () => { if (live) setMarks({}); });   // no banner rather than a broken page
    return () => { live = false; };
  }, [enabled]);
  const confirm = useCallback(async (key) => {
    setError("");
    try { const r = await confirmDraftMark(key); setMarks(r?.marks ?? {}); } catch (e) { setError(signupError(e)); }
  }, []);
  const value = useMemo(() => ({ rows: markRows(marks), confirm, go, error }), [marks, confirm, go, error]);
  return <Marks.Provider value={value}>{children}</Marks.Provider>;
}
const useTeamMarks = () => useContext(Marks);

// the banner, on the page the business is on; the steps of this page first
export function TeamFilledNote({ page }) {
  const { rows, confirm, go, error } = useTeamMarks();
  if (!rows.length || !confirm) return null;
  const sorted = [...rows.filter((r) => r.page === page), ...rows.filter((r) => r.page !== page)];
  return (
    <Alert className="tw:mb-4 tw:border-[var(--zella-info-border)] tw:bg-[var(--zella-info-bg)]">
      <Icon name="info" size="sm" />
      <AlertTitle className="tw:line-clamp-none">Zella Voice filled in some steps for you. Please check them</AlertTitle>
      <AlertDescription>
        <p className="tw:m-0">Change anything that isn't right. When a step looks right, press Looks right. Submit opens when every step is checked.</p>
        <ul className="tw:m-0 tw:mt-2 tw:grid tw:w-full tw:list-none tw:gap-2 tw:p-0">
          {sorted.map((r) => (
            <li key={r.key} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
              <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-medium tw:text-foreground">{r.label}<StatusBadge tone="info">Filled in by Zella Voice</StatusBadge></span>
              <span className="tw:flex tw:gap-2">
                {r.page !== page && go ? <Button variant="outline" size="sm" className={TAP} onClick={() => go(r.page)}>Go there</Button> : null}
                <Button size="sm" className={TAP} onClick={() => confirm(r.key)}><Icon name="check" size="sm" />Looks right</Button>
              </span>
            </li>
          ))}
        </ul>
        {rows.length > 1 ? <Button variant="outline" size="sm" className={`${TAP} tw:mt-2`} onClick={() => confirm("all")}>Everything looks right</Button> : null}
        {error ? <p role="alert" className="tw:m-0 tw:mt-2 tw:text-sm tw:text-[var(--zella-danger)]">{error}</p> : null}
      </AlertDescription>
    </Alert>
  );
}
