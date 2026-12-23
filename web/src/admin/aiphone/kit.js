// The AI and phone views in the shadcn UI Kit (owner, 20 Dec 2026, the approved mock-up KitAiPhone.jsx): one place
// for the kit's classes the views use on their own elements, so every view looks the same. Palette tokens only
// (tokens.css); 44px touch targets (UX-6).
import { buttonVariants } from "@/components/ui/button";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
export const K = {
  tap: TAP,
  btn: `${buttonVariants({})} ${TAP}`,
  ghost: `${buttonVariants({ variant: "outline" })} ${TAP}`,
  stop: `${buttonVariants({ variant: "destructive" })} ${TAP}`,
  link: `${buttonVariants({ variant: "link" })} tw:h-auto tw:min-h-[var(--zella-tap-min)] tw:px-1`,
  muted: "tw:m-0 tw:text-sm tw:text-muted-foreground",
  card: "tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-5 tw:text-card-foreground tw:shadow-sm tw:[&_h3]:m-0 tw:[&_h3]:text-base tw:[&_h3]:font-semibold",
  acts: "tw:flex tw:flex-wrap tw:items-center tw:gap-2",
  vhead: "tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3 tw:[&_h2]:m-0 tw:[&_h2]:text-xl tw:[&_h2]:font-semibold tw:[&_p]:m-0 tw:[&_p]:mt-1 tw:[&_p]:text-muted-foreground",
  sect: "tw:flex tw:flex-wrap tw:items-baseline tw:gap-2 tw:[&_h3]:m-0 tw:[&_h3]:text-base tw:[&_h3]:font-semibold",
  sr: "tw:sr-only",
  tablewrap: "tw:relative tw:w-full tw:overflow-x-auto",
  table: "tw:w-full tw:caption-bottom tw:text-sm tw:[&_tr]:border-b tw:[&_tr]:border-border tw:[&_tbody_tr:last-child]:border-0 tw:[&_th]:h-10 tw:[&_th]:px-2 tw:[&_th]:text-left tw:[&_th]:align-middle tw:[&_th]:font-medium tw:[&_td]:p-2 tw:[&_td]:align-middle",
  inp: "tw:flex tw:flex-col tw:gap-1 tw:text-sm tw:[&_input]:min-h-[var(--zella-tap-min)] tw:[&_input]:w-full tw:[&_input]:rounded-[var(--zella-radius-control)] tw:[&_input]:border tw:[&_input]:border-input tw:[&_input]:bg-card tw:[&_input]:px-3 tw:[&_select]:min-h-[var(--zella-tap-min)] tw:[&_select]:rounded-[var(--zella-radius-control)] tw:[&_select]:border tw:[&_select]:border-input tw:[&_select]:bg-card tw:[&_select]:px-3",
  frow: "tw:grid tw:items-end tw:gap-3 tw:md:grid-cols-[2fr_1fr_2fr_auto]",
  nums: "tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4",
  two: "tw:grid tw:gap-3 tw:lg:grid-cols-2",
  nb: "tw:flex tw:flex-col tw:items-start tw:gap-1 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-border tw:bg-card tw:p-4 tw:text-sm",
  stale: "tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:p-3 tw:text-sm",
  err: "tw:flex tw:flex-col tw:items-start tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)] tw:p-4 tw:text-sm tw:[&_p]:m-0",
  banner: "tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)] tw:p-4 tw:text-sm tw:[&_p]:m-0",
  note: "tw:m-0 tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-3 tw:text-sm",
  done: "tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4 tw:text-sm",
  wait: "tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-[var(--zella-warning-border)] tw:bg-card tw:p-5 tw:[&_h3]:m-0 tw:[&_h3]:text-lg tw:[&_h3]:font-semibold",
  eyebrow: "tw:text-xs tw:font-medium tw:uppercase tw:tracking-wide tw:text-muted-foreground",
  why: "tw:m-0 tw:w-full tw:text-sm tw:text-muted-foreground",
  whyW: "tw:m-0 tw:w-full tw:text-sm tw:text-[var(--zella-warning)]",
  tag: "tw:inline-flex tw:items-center tw:rounded-full tw:border tw:border-border tw:bg-secondary tw:px-2 tw:py-0.5 tw:text-xs tw:font-medium",
  tagW: "tw:inline-flex tw:items-center tw:rounded-full tw:border tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:px-2 tw:py-0.5 tw:text-xs tw:font-medium tw:text-[var(--zella-warning)]",
  // a list row: status, a right note, the title and a line (Numbers, Calls, Receptionists)
  lrow: "tw:grid tw:w-full tw:grid-cols-[auto_1fr] tw:items-center tw:gap-x-3 tw:gap-y-0.5 tw:border-0 tw:border-b tw:border-solid tw:border-border tw:bg-transparent tw:p-3 tw:text-left tw:text-sm tw:min-h-[var(--zella-tap-min)] tw:hover:bg-muted/50 tw:aria-[current=true]:bg-[var(--zella-nav-active)] tw:[&>.r]:justify-self-end tw:[&>.r]:text-xs tw:[&>.r]:text-muted-foreground tw:[&>b]:col-span-2 tw:[&>small]:col-span-2 tw:[&>small]:text-muted-foreground",
  srow: "tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-0 tw:border-b tw:border-solid tw:border-border tw:py-2 tw:text-sm tw:last:border-0 tw:[&_small]:block tw:[&_small]:text-muted-foreground",
  arow: "tw:grid tw:grid-cols-[auto_1fr_auto] tw:items-center tw:gap-3 tw:border-0 tw:border-b tw:border-solid tw:border-border tw:py-2 tw:text-sm tw:last:border-0 tw:[&_small]:block tw:[&_small]:text-muted-foreground tw:[&>.age]:text-xs tw:[&>.age]:text-muted-foreground",
  lfoot: "tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:p-3 tw:text-sm tw:text-muted-foreground",
  // the list beside the chosen item's side panel (the side panel is the pop-up system's)
  ld: "tw:flex tw:flex-col tw:gap-3",
  lcol: "tw:flex tw:flex-col tw:gap-3 tw:overflow-hidden tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-3",
  plain: "tw:m-0 tw:list-none tw:p-0",
  pager: "tw:flex tw:items-center tw:gap-2 tw:text-sm tw:[&_button]:min-h-[var(--zella-tap-min)] tw:[&_button]:min-w-[var(--zella-tap-min)] tw:[&_button]:rounded-[var(--zella-radius-control)] tw:[&_button]:border tw:[&_button]:border-border tw:[&_button]:bg-card",
  slots: "tw:flex tw:flex-wrap tw:gap-2 tw:text-sm tw:[&_.y]:text-[var(--zella-success)]",
  tint: "tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-5",
  dlgFields: "tw:flex tw:flex-col tw:gap-3",
  field: "tw:flex tw:flex-col tw:gap-1 tw:text-sm tw:font-medium tw:[&_input:not([type=checkbox])]:min-h-[var(--zella-tap-min)] tw:[&_input:not([type=checkbox])]:rounded-[var(--zella-radius-control)] tw:[&_input:not([type=checkbox])]:border tw:[&_input:not([type=checkbox])]:border-input tw:[&_input:not([type=checkbox])]:px-3 tw:[&_select]:min-h-[var(--zella-tap-min)] tw:[&_select]:rounded-[var(--zella-radius-control)] tw:[&_select]:border tw:[&_select]:border-input tw:[&_select]:px-3",
  transcript: "tw:m-0 tw:max-h-80 tw:overflow-auto tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-3 tw:text-xs",
  bars: "tw:flex tw:flex-col tw:gap-2",
  brow: "tw:grid tw:grid-cols-[minmax(0,10rem)_1fr_auto] tw:items-center tw:gap-2 tw:text-sm tw:[&_.trk]:h-2 tw:[&_.trk]:overflow-hidden tw:[&_.trk]:rounded-full tw:[&_.trk]:bg-muted tw:[&_.trk>i]:block tw:[&_.trk>i]:h-full tw:[&_.trk>i]:bg-[var(--zella-live)]",
  num: "tw:text-right",
  steps: "tw:m-0 tw:flex tw:flex-wrap tw:gap-2 tw:p-0 tw:text-xs tw:[&>li]:list-none tw:[&>li]:rounded-full tw:[&>li]:border tw:[&>li]:border-border tw:[&>li]:px-2 tw:[&>li]:py-0.5 tw:[&>li.ok]:border-[var(--zella-success-border)] tw:[&>li.ok]:bg-[var(--zella-success-bg)] tw:[&>li.bad]:border-[var(--zella-danger-border)] tw:[&>li.bad]:bg-[var(--zella-danger-bg)] tw:[&>li.bad]:font-semibold tw:[&>li.now]:border-[var(--zella-live)] tw:[&>li.now]:font-semibold",
  kv: "tw:m-0 tw:grid tw:gap-2 tw:text-sm tw:sm:grid-cols-2 tw:[&_dt]:text-muted-foreground tw:[&_dd]:m-0",
};

export { TONE, toneOf, PROVIDER_NAME, providerWord, todayProviders } from "./kitWords.js";
