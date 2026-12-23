import { Icon } from "@/Icon"
import { Toaster as Sonner } from "sonner";

const Toaster = ({
  ...props
}) => {
  return (
    <Sonner
      theme="light"
      className="tw:toaster tw:group"
      icons={{
        success: <Icon name="check_circle" size="sm" />,
        info: <Icon name="info" size="sm" />,
        warning: <Icon name="warning" size="sm" />,
        error: <Icon name="error" size="sm" />,
        loading: <Icon name="progress_activity" size="sm" className="tw:motion-safe:animate-spin" />,
      }}
      style={
        {
          "--normal-bg": "var(--popover)",
          "--normal-text": "var(--popover-foreground)",
          "--normal-border": "var(--border)",
          "--border-radius": "var(--radius)"
        }
      }
      {...props}
    />
  );
}

export { Toaster }
