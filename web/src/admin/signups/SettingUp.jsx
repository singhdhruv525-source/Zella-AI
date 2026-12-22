// Setting up after approval, a card in the signup page's side panel (sql/zella_signup_provision.sql, D-351; ARCHITECTURE
// §10.21.6). Shown once a signup is approved: every step with its state in the server's words, and Try again on a step
// that stopped (businesses.manage). Nothing here buys, connects or sends: each step waits behind its own live switch.
import { useCallback, useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { Spinner } from "@/components/ui/spinner";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { getProvision, retryProvision } from "./draftsApi.js";
import { STEP_TITLES, provisionRefusal, settingUpSummary, stepTone } from "./settingUp.js";

const TAP = "tw:min-h-[var(--zella-tap-min)]";

export function SettingUp({ id }) {
  const [data, setData] = useState(null);
  const [loadError, setLoadError] = useState("");
  const [busy, setBusy] = useState("");
  const [problem, setProblem] = useState("");
  const load = useCallback(async () => {
    try { setData(await getProvision(id)); setLoadError(""); }
    catch (e) { setLoadError(e?.code === "NOT_ALLOWED" ? "You don't have access to the setting up." : "The setting up couldn't load. Try again."); }
  }, [id]);
  useEffect(() => { load(); }, [load]);

  async function retry(step) {
    setBusy(step); setProblem("");
    try { setData(await retryProvision(id, step)); } catch (e) { setProblem(provisionRefusal(e)); } finally { setBusy(""); }
  }

  if (!loadError && data && !data.job) return null;   // not approved yet: nothing to set up
  const steps = Array.isArray(data?.steps) ? data.steps : [];
  return (
    <Card className="tw:gap-3">
      <CardHeader>
        <CardTitle>Setting up</CardTitle>
        <CardDescription>{data ? settingUpSummary(data) || "Starts once the signup is approved." : "Loading"}</CardDescription>
      </CardHeader>
      <CardContent className="tw:grid tw:gap-3 tw:text-sm">
        {loadError ? (
          <div className="tw:grid tw:gap-2"><p role="alert" className="tw:m-0 tw:text-[var(--zella-danger)]">{loadError}</p><Button variant="outline" className={TAP} onClick={load}>Try again</Button></div>
        ) : !data ? <Skeleton className="tw:h-24 tw:w-full" /> : (
          <ol className="tw:m-0 tw:grid tw:list-none tw:gap-3 tw:p-0">
            {steps.map((s) => (
              <li key={s.key} className="tw:grid tw:gap-1 tw:border-b tw:pb-3 tw:last:border-b-0 tw:last:pb-0">
                <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
                  <span className="tw:font-medium">{STEP_TITLES[s.key] ?? "Another step"}</span>
                  <StatusBadge tone={stepTone(s.state)}>{s.state === "done" ? "Done" : s.state === "failed" ? "Stopped" : s.state === "waiting" ? "Waiting" : "Later"}</StatusBadge>
                </div>
                <span className="tw:text-muted-foreground">{s.words}</span>
                {s.retry && data.can_retry ? (
                  <Button variant="outline" className={TAP} disabled={busy !== ""} onClick={() => retry(s.key)}>
                    {busy === s.key ? <Spinner /> : null}Try again
                  </Button>
                ) : null}
              </li>
            ))}
          </ol>
        )}
        {problem ? <p role="alert" className="tw:m-0 tw:text-[var(--zella-danger)]">{problem}</p> : null}
      </CardContent>
    </Card>
  );
}
