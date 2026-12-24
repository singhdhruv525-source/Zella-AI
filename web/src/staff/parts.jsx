// Small parts of the Staff page: a person's face in their own color, the bar of how booked they are, and a day as a timeline.
import { cn } from "@/lib/utils";
import { Button } from "@/components/ui/button";
import { Card as KitCard, CardContent as KitContent, CardHeader as KitHeader } from "@/components/ui/card";
import { useStopped } from "../paymentStopContext";
import { colorOf, initialsOf } from "./staffModel";

// a section of this page has no frame, no fill and no shadow (owner, 24 Dec 2026: "why youre making box around everything?"): a heading, its content and space. Only what
// is pressed or typed in has an outline
export const Card = ({ className, ...p }) => <KitCard className={cn("tw:gap-3 tw:rounded-none tw:border-0 tw:bg-transparent tw:py-0 tw:shadow-none", className)} {...p} />;
export const CardHeader = ({ className, ...p }) => <KitHeader className={cn("tw:px-0", className)} {...p} />;
export const CardContent = ({ className, ...p }) => <KitContent className={cn("tw:px-0", className)} {...p} />;
export const H = "tw:min-h-[var(--zella-tap-min)]", MUTED = "tw:text-muted-foreground", NOTE = "tw:text-xs tw:text-muted-foreground";
export const STRIPES = { backgroundImage: "repeating-linear-gradient(135deg, transparent 0 6px, var(--zella-border) 6px 7px)" };
// a person's color, soft enough for text in both themes, and its edge
export const soft = (color) => ({ background: `color-mix(in oklab, ${colorOf(color)} 14%, var(--zella-card))` });
export const edge = (color) => ({ ...soft(color), borderInlineStart: `4px solid ${colorOf(color)}` });
const LIGHT = { on: "tw:bg-[var(--zella-success)]", break: "tw:bg-[var(--zella-warning)]", off: "tw:bg-[var(--zella-border-strong)]" };
export const Face = ({ name, color, tone, plain, className }) => <span aria-hidden="true" style={{ ...(plain ? { background: "var(--zella-card)" } : soft(color)), boxShadow: `inset 0 0 0 2px ${colorOf(color)}` }} className={cn("tw:relative tw:flex tw:size-10 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:text-sm tw:font-semibold tw:text-foreground", className)}>{initialsOf(name)}{tone && <span className={cn("tw:absolute tw:-end-0.5 tw:-bottom-0.5 tw:size-3.5 tw:rounded-full tw:border-2 tw:border-card", LIGHT[tone])} />}</span>;
export const Light = ({ tone, children }) => <span className="tw:inline-flex tw:items-center tw:gap-2"><span aria-hidden="true" className={cn("tw:size-2 tw:shrink-0 tw:rounded-full", LIGHT[tone])} />{children}</span>;
export const Bar = ({ value, color }) => <span aria-hidden="true" className="tw:block tw:h-1.5 tw:overflow-hidden tw:rounded-full tw:bg-[var(--zella-border)]"><span className="tw:block tw:h-full tw:rounded-full" style={{ width: `${value}%`, background: colorOf(color) }} /></span>;
export const Who = ({ name, color, note, plain }) => <span className="tw:flex tw:min-w-0 tw:items-center tw:gap-3"><Face name={name} color={color} plain={plain} /><span className="tw:min-w-0"><span className="tw:block tw:truncate tw:font-semibold">{name}</span>{note && <span className="tw:block tw:pt-0.5 tw:text-xs">{note}</span>}</span></span>;
// The button that saves, in every panel and dialog of this page. It reads the payment stop itself, so one that is already open stops saving the moment the stop
// begins (review of #1011); a disabled submit button also keeps Enter from sending the form. The database refuses the change too (PAYMENT_REQUIRED).
// always: taking somebody's access away, which stays possible (D-132)
export function WriteButton({ always = false, disabled, className, ...p }) { const stopped = useStopped() && !always; return <Button type="button" className={cn(H, className)} disabled={stopped || Boolean(disabled)} {...p} />; }
// what went wrong, or why the button is off: that stays in view above the buttons, however long the form
export function Problem({ always = false, children }) { const stopped = useStopped() && !always, words = stopped ? "Changes are paused until the plan payment is made." : children; return words ? <p role="alert" className={cn("tw:m-0 tw:text-sm", stopped ? "tw:sticky tw:-bottom-4 tw:z-10 tw:bg-[var(--zella-card)] tw:py-3 tw:font-medium" : "tw:text-destructive")}>{words}</p> : null; }
