// Presentation geometry for MeasurementScale. Positions display values on an axis; it does no protocol
// arithmetic (bounds are computed by the SDK, or are labeled example constants).

/** Maps `value` from `domain` to `range`, clamped to the range. */
export function scaleX(value: number, domain: readonly [number, number], range: readonly [number, number]): number {
  const [d0, d1] = domain;
  const [r0, r1] = range;
  if (!(d1 > d0)) throw new RangeError("domain must be increasing");
  const t = (value - d0) / (d1 - d0);
  const clamped = Math.min(1, Math.max(0, t));
  return r0 + clamped * (r1 - r0);
}

/** Text anchor that keeps a label inside the plot: labels in the right half grow leftward. */
export function labelAnchor(x: number, range: readonly [number, number]): "start" | "end" {
  return x > (range[0] + range[1]) / 2 ? "end" : "start";
}
