import * as React from "react"
import { cva } from "class-variance-authority";
import { cn } from "@/lib/utils"
import { Slot } from "radix-ui"

const buttonVariants = cva(
  "tw:inline-flex tw:shrink-0 tw:items-center tw:justify-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:text-sm tw:font-semibold tw:whitespace-nowrap tw:motion-safe:transition-all tw:outline-none tw:focus-visible:border-ring tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:disabled:pointer-events-none tw:disabled:opacity-50 tw:aria-invalid:border-destructive tw:aria-invalid:ring-destructive/20 tw:[&_svg]:pointer-events-none tw:[&_svg]:shrink-0 tw:[&_svg:not([class*=size-])]:size-4",
  {
    variants: {
      variant: {
        default: "tw:bg-primary tw:text-primary-foreground tw:hover:bg-primary/90",
        destructive:
          "tw:bg-destructive tw:text-destructive-foreground tw:hover:bg-destructive/90 tw:focus-visible:ring-destructive/20",
        outline:
          "tw:border tw:bg-background tw:shadow-xs tw:hover:bg-accent tw:hover:text-accent-foreground",
        secondary:
          "tw:bg-secondary tw:text-secondary-foreground tw:hover:bg-secondary/80",
        ghost:
          "tw:hover:bg-accent tw:hover:text-accent-foreground",
        link: "tw:text-primary tw:underline-offset-4 tw:hover:underline",
      },
      size: {
        default: "tw:h-[var(--zella-tap-min)] tw:px-4 tw:py-2 tw:has-[>svg]:px-3",
        xs: "tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:h-6 tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:px-2 tw:text-xs tw:has-[>svg]:px-1.5 tw:[&_svg:not([class*=size-])]:size-3",
        sm: "tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:h-8 tw:gap-1.5 tw:rounded-[var(--zella-radius-control)] tw:px-3 tw:has-[>svg]:px-2.5",
        lg: "tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:h-10 tw:rounded-[var(--zella-radius-control)] tw:px-6 tw:has-[>svg]:px-4",
        icon: "tw:size-[var(--zella-tap-min)]",
        "icon-xs": "tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:pointer-coarse:min-w-[var(--zella-tap-min)] tw:size-6 tw:rounded-[var(--zella-radius-control)] tw:[&_svg:not([class*=size-])]:size-3",
        "icon-sm": "tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:pointer-coarse:min-w-[var(--zella-tap-min)] tw:size-8",
        "icon-lg": "tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:pointer-coarse:min-w-[var(--zella-tap-min)] tw:size-10",
      },
    },
    defaultVariants: {
      variant: "default",
      size: "default",
    },
  }
)

function Button({
  className,
  variant = "default",
  size = "default",
  asChild = false,
  ...props
}) {
  const Comp = asChild ? Slot.Root : "button"

  return (
    <Comp
      data-slot="button"
      data-variant={variant}
      data-size={size}
      className={cn(buttonVariants({ variant, size, className }))}
      {...props}
    />
  )
}

export { Button, buttonVariants }
