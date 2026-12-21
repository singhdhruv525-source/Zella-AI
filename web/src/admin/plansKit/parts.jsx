// Small shared pieces of the Plans and offers page (UI Kit): a card heading, a number tile, a row of filter chips,
// and the reads through the owner-provision-business edge function or a database function.
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardTitle } from "@/components/ui/card";
import { TAP } from "./io.js";

export const H2 = ({ children, id }) => <CardTitle><h2 id={id} className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;

export function Stat({ label, value, note, need = false }) {
  return (
    <Card className="tw:gap-1 tw:py-4">
      <CardContent className="tw:px-4">
        <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
        <div className={`tw:text-2xl tw:font-semibold ${need ? "tw:text-[var(--zella-warning)]" : ""}`}>{value}</div>
        {note && <div className="tw:text-xs tw:text-muted-foreground">{note}</div>}
      </CardContent>
    </Card>
  );
}

// chips: [{ key, label, count }]; count null shows no number (unknown is never 0)
export function Chips({ label, chips, value, onChange }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-2">
      {chips.map((c) => (
        <Button key={c.key} type="button" variant={value === c.key ? "secondary" : "ghost"} size="sm" className={TAP}
          aria-pressed={value === c.key} onClick={() => onChange(c.key)}>
          {c.label}{Number.isSafeInteger(c.count) && <span className="tw:text-xs tw:text-muted-foreground">{c.count.toLocaleString("en-US")}</span>}
        </Button>
      ))}
    </div>
  );
}
