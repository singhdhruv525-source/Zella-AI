// Create a business: the steps across the top (owner-approved mock-up, 14 Dec 2026), on the kit's Stepper 7: one
// numbered item per setup group with its name and a line under it, joined by lines; under them, the open group's own
// steps. groups: railGroups(...); onPick(item) opens a step (the wizard's own request, which guards unsaved changes).
import { Icon } from "@/Icon";
import { groupNote, groupView } from "./setupStepper.js";

const DOT = {
  done: "tw:bg-[var(--zella-primary)] tw:text-[var(--zella-on-primary)]",
  current: "tw:border-2 tw:border-[var(--zella-live)] tw:bg-card tw:text-foreground",
  attention: "tw:bg-[var(--zella-warning)] tw:text-white",
  todo: "tw:border tw:border-[var(--zella-border-strong)] tw:bg-card tw:text-muted-foreground",
};

export default function SetupStepper({ groups, onPick, disabled }) {
  const views = groups.map(groupView);
  const open = views.find((g) => g.state === "current");
  return (
    <nav aria-label="Setup steps" className="tw:flex tw:flex-col tw:gap-4">
      <ol className="tw:m-0 tw:flex tw:list-none tw:p-0">
        {views.map((g, i) => (
          <li key={g.name} className="tw:relative tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:items-center tw:text-center">
            {/* the line after a group follows its completion, also while it is open (CodeAnt on #837) */}
            {i < views.length - 1 && (
              <span aria-hidden="true"
                className={`tw:absolute tw:top-[21px] tw:left-[calc(50%+1.25rem)] tw:h-0.5 tw:w-[calc(100%-2.5rem)] ${g.settled ? "tw:bg-[var(--zella-primary)]" : "tw:bg-[var(--zella-border)]"}`} />
            )}
            <button type="button" disabled={disabled || g.locked} onClick={() => g.target && onPick(g.target)}
              aria-current={g.state === "current" ? "step" : undefined} aria-label={`${g.name}: ${groupNote(g)}`}
              className="tw:relative tw:flex tw:w-full tw:min-w-0 tw:min-h-11 tw:flex-col tw:items-center tw:gap-1.5 tw:rounded-[var(--zella-radius-control)] tw:bg-transparent tw:px-1 tw:py-1.5 tw:disabled:cursor-default">
              <span aria-hidden="true" className={`tw:flex tw:size-7 tw:items-center tw:justify-center tw:rounded-full tw:text-xs tw:font-semibold ${DOT[g.state]}`}>
                {g.state === "done" ? <Icon name="check" size="sm" /> : g.state === "attention" ? "!" : i + 1}
              </span>
              <span className={`tw:text-sm tw:leading-tight tw:[overflow-wrap:anywhere] tw:hyphens-auto ${g.state === "todo" ? "tw:text-muted-foreground" : "tw:font-medium tw:text-foreground"}`}>{g.name}</span>
              <span className="tw:text-xs tw:text-muted-foreground tw:max-sm:hidden">{groupNote(g)}</span>
            </button>
          </li>
        ))}
      </ol>
      {open && open.items.length > 1 && (
        <ol aria-label={`${open.name} steps`} className="tw:m-0 tw:flex tw:list-none tw:flex-wrap tw:justify-center tw:gap-1 tw:self-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-1">
          {open.items.map((s) => (
            <li key={s.key}>
              <button type="button" disabled={disabled || s.disabled} onClick={() => onPick(s)} aria-current={s.current ? "step" : undefined} aria-label={s.ariaLabel}
                className={`tw:inline-flex tw:min-h-9 tw:items-center tw:gap-1.5 tw:rounded-[calc(var(--zella-radius-control)-2px)] tw:px-3 tw:text-sm ${s.current ? "tw:bg-card tw:font-semibold tw:text-foreground tw:shadow-sm" : "tw:bg-transparent tw:text-muted-foreground"}`}>
                {s.state === "done" && <Icon name="check" size="sm" className="tw:text-[var(--zella-success)]" />}
                {s.state === "failed" && <Icon name="error" size="sm" className="tw:text-[var(--zella-warning)]" />}
                {s.label}
                {s.state === "optional" && <span className="tw:text-xs">(optional)</span>}
              </button>
            </li>
          ))}
        </ol>
      )}
    </nav>
  );
}
