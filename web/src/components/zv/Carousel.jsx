// A carousel ported by hand from the owner's shadcn UI Kit ("carousel3", Dots; read only, nothing installed). The kit
// builds it on Embla; this project has no Embla, so the same behaviour is written here without a new package: one or
// two slides in view, previous and next arrows, dots (the current one long), the arrow keys, and a swipe on touch.
// Motion is off when the person asks for reduced motion.
import { Children, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Icon } from "@/Icon";

// label: what the carousel holds, for screen readers; index, onIndex: the first slide in view (controlled when given)
export function Carousel({ label, children, index: given, onIndex, className = "" }) {
  const slides = Children.toArray(children);
  const [own, setOwn] = useState(0);
  const index = given ?? own;
  const start = useRef(null);
  const go = (n) => {
    const next = Math.max(0, Math.min(slides.length - 1, n));
    if (onIndex) onIndex(next); else setOwn(next);
  };
  const keys = (e) => {
    if (e.key === "ArrowLeft") { e.preventDefault(); go(index - 1); }
    if (e.key === "ArrowRight") { e.preventDefault(); go(index + 1); }
  };
  return (
    <div className={`tw:grid tw:w-full tw:min-w-0 tw:max-w-full tw:gap-3 ${className}`}>
      <div role="region" aria-roledescription="carousel" aria-label={label} tabIndex={0} onKeyDown={keys}
        className="tw:relative tw:min-w-0 tw:overflow-hidden tw:rounded-[var(--zella-radius-lg)] tw:outline-none tw:focus-visible:ring-2 tw:focus-visible:ring-[var(--zella-focus)]">
        <div className="tw:overflow-hidden tw:px-1 tw:py-1"
          onPointerDown={(e) => { if (e.pointerType === "touch") start.current = e.clientX; }}
          onPointerUp={(e) => { if (start.current === null) return; const dx = e.clientX - start.current; start.current = null; if (Math.abs(dx) > 40) go(index + (dx < 0 ? 1 : -1)); }}>
          <div className="tw:flex tw:[--slide:100%] tw:sm:[--slide:50%] tw:motion-safe:transition-transform tw:motion-safe:duration-300"
            style={{ transform: `translateX(calc(${-index} * var(--slide)))` }}>
            {slides.map((s, i) => (
              <div key={i} role="group" aria-roledescription="slide" aria-label={`${i + 1} of ${slides.length}`} className="tw:shrink-0 tw:basis-full tw:px-1.5 tw:sm:basis-1/2">{s}</div>
            ))}
          </div>
        </div>
      </div>
      <div className="tw:flex tw:items-center tw:justify-between tw:gap-2">
        <Button variant="outline" size="icon" className="tw:size-11 tw:rounded-full" aria-label="Previous" disabled={index === 0} onClick={() => go(index - 1)}><Icon name="chevron_left" /></Button>
        <div className="tw:flex tw:items-center">
          {slides.map((_, i) => (
            <button key={i} type="button" aria-label={`Go to slide ${i + 1}`} aria-current={i === index ? "true" : undefined} onClick={() => go(i)}
              className="tw:grid tw:h-11 tw:min-w-7 tw:place-items-center">
              <span className={`tw:block tw:h-2.5 tw:rounded-full tw:border tw:motion-safe:transition-all ${i === index ? "tw:w-8 tw:bg-primary" : "tw:w-2.5 tw:bg-[var(--zella-subtle)]"}`} />
            </button>
          ))}
        </div>
        <Button variant="outline" size="icon" className="tw:size-11 tw:rounded-full" aria-label="Next" disabled={index >= slides.length - 1} onClick={() => go(index + 1)}><Icon name="chevron_right" /></Button>
      </div>
    </div>
  );
}
