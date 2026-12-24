import * as React from "react";

import { cn } from "@/lib/utils";

const keyframes = `@keyframes ui-beam{from{stroke-dashoffset:var(--beam-from)}to{stroke-dashoffset:var(--beam-to)}}`;

// The kit's Animated Beam: a line between two elements with a light moving along it. Redrawn when either one moves or resizes.
// Decoration only (aria-hidden); with reduced motion the line stays and the light is hidden.
function AnimatedBeam({
  containerRef,
  fromRef,
  toRef,
  curvature = 0,
  reverse = false,
  duration = 2,
  delay = 0,
  beamLength = 20,
  pathColor = "var(--muted-foreground)",
  pathWidth = 2,
  pathOpacity = 0.2,
  gradientStartColor = "var(--zella-bar-2)",
  gradientStopColor = "var(--zella-bar-1)",
  startXOffset = 0,
  startYOffset = 0,
  endXOffset = 0,
  endYOffset = 0,
  className,
  ...props
}) {
  const id = React.useId().replace(/:/g, "");
  const [geometry, setGeometry] = React.useState({
    d: "",
    width: 0,
    height: 0,
    x1: 0,
    y1: 0,
    x2: 0,
    y2: 0,
  });

  React.useEffect(() => {
    const update = () => {
      const container = containerRef.current;
      const from = fromRef.current;
      const to = toRef.current;
      if (!container || !from || !to) return;
      const box = container.getBoundingClientRect();
      const a = from.getBoundingClientRect();
      const b = to.getBoundingClientRect();
      const x1 = a.left - box.left + a.width / 2 + startXOffset;
      const y1 = a.top - box.top + a.height / 2 + startYOffset;
      const x2 = b.left - box.left + b.width / 2 + endXOffset;
      const y2 = b.top - box.top + b.height / 2 + endYOffset;
      const cx = (x1 + x2) / 2;
      const cy = (y1 + y2) / 2 - curvature;
      setGeometry({
        d: `M ${x1},${y1} Q ${cx},${cy} ${x2},${y2}`,
        width: box.width,
        height: box.height,
        x1,
        y1,
        x2,
        y2,
      });
    };

    update();
    const observer = new ResizeObserver(update);
    for (const el of [containerRef.current, fromRef.current, toRef.current]) {
      if (el) observer.observe(el);
    }
    return () => observer.disconnect();
  }, [
    containerRef,
    fromRef,
    toRef,
    curvature,
    startXOffset,
    startYOffset,
    endXOffset,
    endYOffset,
  ]);

  // pathLength=100 lets the light's length and offset be written as percentages.
  const gap = 100 - beamLength;
  // The light starts before the line begins and leaves after it ends.
  const range = reverse
    ? { from: -100, to: beamLength }
    : { from: beamLength, to: -100 };

  return (
    <>
      <style href="ui-animated-beam-keyframes" precedence="default">
        {keyframes}
      </style>
      <svg
        aria-hidden="true"
        data-slot="animated-beam"
        width={geometry.width}
        height={geometry.height}
        viewBox={`0 0 ${geometry.width} ${geometry.height}`}
        fill="none"
        className={cn(
          "tw:pointer-events-none tw:absolute tw:inset-0 tw:overflow-visible",
          className,
        )}
        {...props}
      >
        <defs>
          <linearGradient
            id={`beam-${id}`}
            gradientUnits="userSpaceOnUse"
            x1={reverse ? geometry.x2 : geometry.x1}
            y1={reverse ? geometry.y2 : geometry.y1}
            x2={reverse ? geometry.x1 : geometry.x2}
            y2={reverse ? geometry.y1 : geometry.y2}
          >
            <stop offset="0" stopColor={gradientStartColor} />
            <stop offset="1" stopColor={gradientStopColor} />
          </linearGradient>
        </defs>
        <path
          d={geometry.d}
          stroke={pathColor}
          strokeWidth={pathWidth}
          strokeOpacity={pathOpacity}
          strokeLinecap="round"
        />
        <path
          d={geometry.d}
          pathLength={100}
          stroke={`url(#beam-${id})`}
          strokeWidth={pathWidth}
          strokeLinecap="round"
          strokeDasharray={`${beamLength} ${gap + 100}`}
          className="tw:motion-reduce:hidden"
          style={
            {
              "--beam-from": range.from,
              "--beam-to": range.to,
              strokeDashoffset: range.from,
              animation: `ui-beam ${duration}s linear ${delay}s infinite`,
            }
          }
        />
      </svg>
    </>
  );
}

export { AnimatedBeam };
