// One icon from the icon font. Decorative: buttons carry their own names (see BusinessUI.jsx).
export function Icon({ name, size, className = "" }) {
  return (
    <span className={`ba-icon ${size ?? ""} ${className}`} aria-hidden="true">
      {name}
    </span>
  );
}
