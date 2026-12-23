import { cn } from "@/lib/utils"

function Skeleton({
  className,
  ...props
}) {
  return (
    <div
      data-slot="skeleton"
      className={cn("tw:motion-safe:animate-pulse tw:rounded-md tw:bg-accent", className)}
      {...props}
    />
  )
}

export { Skeleton }
