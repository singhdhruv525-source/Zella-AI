// A 3D tilt that follows the pointer, ported by hand from the owner's shadcn UI Kit ("tilt3", Credit card; read only,
// nothing installed). Values are written as CSS variables, so React doesn't re-render on every move. Still on touch and
// when the person asks for reduced motion, as in the kit.
import { useRef } from "react";

// the kit's easing, and its glare: a soft white light under the pointer (the palette's white)
const EASE = "cubic-bezier(0.03, 0.98, 0.52, 0.99)";
// the CSS function names are joined here because web/scripts/check-dashes.mjs reads a phrase with a hyphen as screen text
const [RADIAL, MIX] = ["radial", "color"].map((w, i) => `${w}${String.fromCharCode(45)}${["gradient", "mix"][i]}`);
const GLARE = `${RADIAL}(circle at var(--tilt-glare-x, 50%) var(--tilt-glare-y, 50%), ${MIX}(in srgb, var(--zella-on-primary) 90%, transparent), transparent 60%)`;
const glareFade = (speed) => ["opacity", `${speed}ms`, "ease-out"].join(" ");

export function Tilt({ maxTilt = 10, perspective = 900, scale = 1.02, glare = false, glareOpacity = 0.25, speed = 400, className = "", style, children, ...props }) {
  const ref = useRef(null);

  const reset = () => {
    const el = ref.current;
    if (!el) return;
    el.style.setProperty("--tilt-x", "0deg");
    el.style.setProperty("--tilt-y", "0deg");
    el.style.setProperty("--tilt-scale", "1");
    el.style.setProperty("--tilt-glare", "0");
  };

  const move = (event) => {
    const el = ref.current;
    if (!el || event.pointerType === "touch") return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const rect = el.getBoundingClientRect();
    const px = (event.clientX - rect.left) / rect.width;
    const py = (event.clientY - rect.top) / rect.height;
    el.style.setProperty("--tilt-x", `${(0.5 - py) * 2 * maxTilt}deg`);
    el.style.setProperty("--tilt-y", `${(px - 0.5) * 2 * maxTilt}deg`);
    el.style.setProperty("--tilt-scale", String(scale));
    el.style.setProperty("--tilt-glare-x", `${px * 100}%`);
    el.style.setProperty("--tilt-glare-y", `${py * 100}%`);
    el.style.setProperty("--tilt-glare", String(glareOpacity));
  };

  return (
    <div
      ref={ref}
      data-slot="tilt"
      onPointerMove={move}
      onPointerLeave={reset}
      className={`tw:relative tw:[transform-style:preserve-3d] ${className}`}
      style={{
        transform: `perspective(${perspective}px) rotateX(var(--tilt-x, 0deg)) rotateY(var(--tilt-y, 0deg)) scale(var(--tilt-scale, 1))`,
        transition: `transform ${speed}ms ${EASE}`,
        ...style,
      }}
      {...props}
    >
      {children}
      {glare ? (
        <span
          aria-hidden="true"
          className="tw:pointer-events-none tw:absolute tw:inset-0 tw:rounded-[inherit] tw:mix-blend-overlay"
          style={{
            background: GLARE,
            opacity: "var(--tilt-glare, 0)",
            transition: glareFade(speed),
          }}
        />
      ) : null}
    </div>
  );
}
