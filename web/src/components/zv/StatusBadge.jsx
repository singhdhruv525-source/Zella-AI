import { cn } from "@/lib/utils";

const TONES = {
  neutral: "tw:bg-secondary tw:text-secondary-foreground tw:border-border",
  success: "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)] tw:border-[var(--zella-success-border)]",
  warning: "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)] tw:border-[var(--zella-warning-border)]",
  danger: "tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)] tw:border-[var(--zella-danger-border)]",
  info: "tw:bg-[var(--zella-info-bg)] tw:text-[var(--zella-info)] tw:border-[var(--zella-info-border)]",
};

// A status always carries a word; colour only supports it (UX-14). Without a word it renders nothing.
export function StatusBadge({ tone = "neutral", children, className }) {
  const word = typeof children === "string" ? children.trim() : children;
  if (word === undefined || word === null || word === "" || word === false) {
    if (import.meta.env?.DEV) console.warn("StatusBadge needs a word (UX-14)");
    return null;
  }
  return (
    <span
      data-tone={tone}
      className={cn(
        "zv tw:inline-flex tw:items-center tw:gap-1 tw:rounded-full tw:border tw:px-2 tw:py-0.5 tw:text-xs tw:font-medium tw:whitespace-nowrap",
        TONES[tone] ?? TONES.neutral,
        className,
      )}
    >
      {word}
    </span>
  );
}
