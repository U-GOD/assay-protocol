// The D-003 bound and the margin to it. The bound must equal AssayRouter.unlockCallback exactly:
//   exact input:  bound = floor(baseline * (10_000 - bps) / 10_000)
//   exact output: bound = ceil(baseline * (10_000 + bps) / 10_000)
// Tests compare these with values the router emitted on a local chain.
import type { Measurement } from "./types.js";

const BPS = 10_000n;

export function boundFor(baseline: bigint, maxExtraBps: number, exactInput: boolean): bigint {
  if (baseline < 0n) throw new RangeError("baseline must not be negative");
  if (!Number.isInteger(maxExtraBps) || maxExtraBps < 0 || maxExtraBps > 10_000) throw new RangeError("maxExtraBps out of range");
  const bps = BigInt(maxExtraBps);
  return exactInput ? (baseline * (BPS - bps)) / BPS : (baseline * (BPS + bps) + BPS - 1n) / BPS;
}

/** True when `actual` is inside the envelope, with the router's comparison (equality is inside). */
export function withinBound(actual: bigint, bound: bigint, exactInput: boolean): boolean {
  return exactInput ? actual >= bound : actual <= bound;
}

/**
 * Margin to the bound in basis points of the baseline, rounded conservatively: inside the envelope down (headroom
 * is never overstated), past the bound up (a breach is never understated, and is at least 1). Its sign therefore
 * always agrees with the outcome. A zero baseline gives 0 inside and -1 past the bound.
 */
export function marginBps(baseline: bigint, bound: bigint, actual: bigint, exactInput: boolean): number {
  const inside = withinBound(actual, bound, exactInput);
  const diff = exactInput ? actual - bound : bound - actual; // >= 0 inside
  if (baseline === 0n) return inside ? 0 : -1;
  const abs = (diff < 0n ? -diff : diff) * BPS;
  if (inside) return Number(abs / baseline); // rounded down: headroom is never overstated
  const up = (abs + baseline - 1n) / baseline; // rounded up: a breach is never understated
  return -Number(up > 0n ? up : 1n);
}

export function measurementOf(input: {
  baseline: bigint;
  actual: bigint;
  maxExtraBps: number;
  hallmarkVersion: number;
  exactInput: boolean;
  /** The bound the router emitted, when it emitted one (violations). Checked against the D-003 computation. */
  emittedBound?: bigint;
}): Measurement {
  const bound = boundFor(input.baseline, input.maxExtraBps, input.exactInput);
  if (input.emittedBound !== undefined && input.emittedBound !== bound) {
    throw new Error(`Router bound ${input.emittedBound} differs from the D-003 bound ${bound}; refusing to report a measurement.`);
  }
  return {
    baseline: input.baseline,
    bound,
    actual: input.actual,
    maxExtraBps: input.maxExtraBps,
    hallmarkVersion: input.hallmarkVersion,
    marginBps: marginBps(input.baseline, bound, input.actual, input.exactInput),
  };
}
