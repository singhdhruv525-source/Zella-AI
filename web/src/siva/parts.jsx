// Small pieces the receptionist's page's tabs share.
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Icon } from "@/Icon";
import { TINT } from "../tasks/taskLook";

export { TINT };
export const H = "tw:min-h-[var(--zella-tap-min)]", MUTED = "tw:text-muted-foreground", NOTE = "tw:m-0 tw:text-xs tw:text-muted-foreground";
export const PICK = "tw:rounded-xl tw:border tw:border-[var(--zella-border-strong)] tw:has-data-[state=checked]:border-[var(--zella-live)] tw:has-data-[state=checked]:bg-[var(--zella-primary-soft)]";
export const Dot = ({ icon, tint }) => <span aria-hidden="true" className={cn("tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full", TINT[tint])}><Icon name={icon} size="sm" /></span>;
export const Tag = ({ tint, children }) => <Badge className={cn("tw:border-0", TINT[tint])}>{children}</Badge>;
export const TextButton = ({ className, ...props }) => <Button type="button" variant="ghost" className={cn(H, "tw:px-3", className)} {...props} />;
export const Box = ({ id, title, sub, action, className, children }) => (
  <Card className={cn("tw:gap-4", className)}>
    <CardHeader><CardTitle className="tw:text-base"><h2 id={id} className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2></CardTitle>{sub && <CardDescription>{sub}</CardDescription>}
      {action && <div className="tw:col-start-2 tw:row-span-2 tw:row-start-1 tw:-mt-3.5 tw:-mb-2.5 tw:-me-3 tw:self-start tw:justify-self-end">{action}</div>}</CardHeader>
    <CardContent className="tw:flex tw:flex-col tw:gap-4">{children}</CardContent>
  </Card>
);
export const Columns = ({ left, right }) => <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]"><div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">{left}</div><div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">{right}</div></div>;
export const List = ({ className, children }) => <ul className={cn("tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0", className)}>{children}</ul>;
// what lives in Settings and the receptionist also uses
export const InSettings = ({ base, onGo, sub }) => (
  <Box title="In Settings" sub={sub}><ul className="tw:-mx-3 tw:-my-1 tw:list-none tw:p-0">{[["Opening hours", "settings/profile/hours"], ["Services", "settings/receptionist/services"], ["Booking rules", "settings/receptionist/booking"], ["Languages", "settings/receptionist/languages"]].map(([l, to]) => <li key={to}><Button asChild variant="ghost" className={cn(H, "tw:w-full tw:justify-between tw:px-3 tw:font-normal")}><a href={`${base}/${to}`} onClick={(e) => { if (e.metaKey || e.ctrlKey || e.shiftKey || e.button) return; e.preventDefault(); onGo(to); }}>{l}<Icon name="chevron_right" size="sm" /></a></Button></li>)}</ul></Box>
);
