import { cn } from "@/lib/utils"
import { Icon } from "@/Icon"

// The kit's Spinner with our icon set (Material Symbols, not lucide) and motion only when the person allows it.
function Spinner({ className, label = "Loading", ...props }) {
  return (
    <span role="status" aria-label={label} className={cn("tw:inline-flex tw:motion-safe:animate-spin", className)} {...props}>
      <Icon name="progress_activity" size="sm" />
    </span>
  )
}

export { Spinner }
