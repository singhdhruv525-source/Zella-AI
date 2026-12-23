import * as React from "react"
import { cn } from "@/lib/utils"
import { Icon } from "@/Icon"
import { Checkbox as CheckboxPrimitive } from "radix-ui"

function Checkbox({
  className,
  ...props
}) {
  return (
    <CheckboxPrimitive.Root
      data-slot="checkbox"
      className={cn(
        "tw:peer tw:relative tw:after:absolute tw:after:-inset-[14px] tw:after:content-[''] tw:size-4 tw:shrink-0 tw:rounded-[4px] tw:border tw:border-input tw:shadow-xs tw:motion-safe:transition-shadow tw:outline-none tw:focus-visible:border-ring tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:disabled:cursor-not-allowed tw:disabled:opacity-50 tw:aria-invalid:border-destructive tw:aria-invalid:ring-destructive/20 tw:data-[state=checked]:border-selected tw:data-[state=checked]:bg-selected tw:data-[state=checked]:text-primary-foreground",
        className
      )}
      {...props}
    >
      <CheckboxPrimitive.Indicator
        data-slot="checkbox-indicator"
        className="tw:grid tw:place-content-center tw:text-current tw:motion-safe:transition-none"
      >
        <Icon name="check" className="tw:text-[14px]" />
      </CheckboxPrimitive.Indicator>
    </CheckboxPrimitive.Root>
  )
}

export { Checkbox }
