import * as React from "react"
import { cn } from "@/lib/utils"
import { Progress as ProgressPrimitive } from "radix-ui"
import { progressPercent } from "@/lib/progress.js"

function Progress({
  className,
  value,
  max = 100,
  ...props
}) {
  return (
    <ProgressPrimitive.Root
      data-slot="progress"
      className={cn(
        "tw:relative tw:h-2 tw:w-full tw:overflow-hidden tw:rounded-full tw:bg-primary/20",
        className
      )}
      value={value}
      max={max}
      {...props}
    >
      <ProgressPrimitive.Indicator
        data-slot="progress-indicator"
        className="tw:h-full tw:w-full tw:flex-1 tw:bg-primary tw:motion-safe:transition-all"
        style={{ transform: `translateX(-${100 - progressPercent(value, max)}%)` }}
      />
    </ProgressPrimitive.Root>
  )
}

export { Progress }
