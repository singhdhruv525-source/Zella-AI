// Kit parts for a settings panel that loads one record and saves it with settings/SettingsKit.jsx useForm (the voice and
// languages panels, shared by the admin's business page and the business's own Settings). The behaviour stays with
// useAsync and useForm (the leave guard, keeping what the server saved); these only draw it in the kit's look.
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Icon } from "@/Icon";
import { cn } from "@/lib/utils";
import { StateView } from "./StateView.jsx";

// A settings panel's card: a title, its line, and the body
export function PanelCard({ id, title, sub, children }) {
  return (
    <Card id={id} tabIndex={id ? -1 : undefined} className="zv tw:min-w-0 tw:scroll-mt-4 tw:outline-none">
      <CardHeader>
        <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2></CardTitle>
        {sub && <CardDescription>{sub}</CardDescription>}
      </CardHeader>
      <CardContent className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">{children}</CardContent>
    </Card>
  );
}

// The load's states (useAsync): loading, and a failed read as an error with Try again that never shows the server's own
// text (UX-10, SEC-14); then the panel itself.
// A reread that fails after the panel loaded keeps the editor, and its unsaved changes, on screen with a stale notice;
// the editor keeps one place in the tree, so it is never remounted (CodeAnt on pull request 816)
export function PanelLoad({ state, title, what, children }) {
  if (state.error && !state.data) {
    return (
      <PanelCard title={title}>
        <StateView state="error" title={`${what} didn't load`} detail="Nothing was changed. Try again." onRetry={state.reload} retrying={state.loading} />
      </PanelCard>
    );
  }
  if (state.loading && !state.data) return <PanelCard title={title}><StateView state="loading" rows={2} /></PanelCard>;
  return <>{state.error ? <StateView state="stale" detail={`${what} didn't refresh. What you see is from before; nothing was changed.`} onRetry={state.reload} retrying={state.loading} /> : null}{children(state.data)}</>;
}

const NOTE = {
  warn: ["tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]", "warning", "tw:text-[var(--zella-warning)]"],
  info: ["tw:border-border tw:bg-[var(--zella-alt)]", "info", "tw:text-muted-foreground"],
};
// A note inside a panel, in words (role status)
export function PanelNote({ tone = "info", children }) {
  if (!children) return null;
  const [box, icon, mark] = NOTE[tone] ?? NOTE.info;
  return (
    <div role="status" className={cn("tw:flex tw:items-start tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:px-3 tw:py-2 tw:text-sm tw:text-foreground", box)}>
      <Icon name={icon} size="sm" className={cn("tw:mt-0.5 tw:shrink-0", mark)} /><span className="tw:min-w-0">{children}</span>
    </div>
  );
}

// Cancel and Save for a useForm form: what happened (saved, an error, unsaved changes) in words on the left
export function PanelSaveBar({ form, onSave, disabled, label = "Save changes" }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-end tw:gap-2 tw:border-t tw:pt-4">
      <span className="tw:me-auto tw:text-sm">
        {form.status.error ? <span className="tw:text-[var(--zella-danger)]" role="alert">{form.status.error}</span>
          : form.status.text && !form.dirty ? <span className="tw:text-[var(--zella-success)]" role="status">{form.status.text}</span>
            : form.dirty ? <span className="tw:text-muted-foreground">Unsaved changes</span> : ""}
      </span>
      <Button type="button" variant="outline" onClick={form.cancel} disabled={!form.dirty || form.busy}>Cancel</Button>
      <Button type="button" onClick={onSave} disabled={!form.dirty || form.busy || disabled}>{form.busy ? "Saving…" : label}</Button>
    </div>
  );
}
