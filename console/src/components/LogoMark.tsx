interface LogoMarkProps {
  size?: number;
  title?: string;
  className?: string;
}

/**
 * The calibrated A: two caliper strokes with a datum crossbar and a pink measurement tick.
 * The mark is one color plus the pink token, so it survives light and dark surfaces.
 */
export function LogoMark({ size = 28, title, className }: LogoMarkProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 32 32"
      fill="none"
      className={className}
      role={title ? "img" : undefined}
      aria-hidden={title ? undefined : true}
      focusable="false"
    >
      {title ? <title>{title}</title> : null}
      <path d="M4.8 26.2 15.1 5.4" stroke="currentColor" strokeWidth="2.7" strokeLinecap="square" />
      <path d="M16.9 5.4 27.2 26.2" stroke="currentColor" strokeWidth="2.7" strokeLinecap="square" />
      <path d="M10.2 18.6h11.2" stroke="currentColor" strokeWidth="1.6" strokeLinecap="square" />
      <rect x="23.8" y="15.9" width="3.9" height="5.4" fill="var(--pink)" />
    </svg>
  );
}
