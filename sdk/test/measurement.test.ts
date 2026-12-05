import { describe, expect, it } from "vitest";
import { boundFor, marginBps, withinBound } from "../src/index.js";
import { measurementOf } from "../src/measurement.js";

describe("D-003 bound", () => {
  it("matches the router on the DevStack swap (DEVSTACK.md section 5)", () => {
    expect(boundFor(996503243133298050n, 30, true)).toBe(993513733403898155n);
  });
  it("rounds down for exact input and up for exact output", () => {
    expect(boundFor(10_001n, 30, true)).toBe(9_970n); // 9970.997
    expect(boundFor(10_001n, 30, false)).toBe(10_032n); // 10031.003
    expect(boundFor(10_000n, 30, false)).toBe(10_030n); // exact, no rounding
    expect(boundFor(0n, 30, true)).toBe(0n);
    expect(boundFor(5n, 10_000, true)).toBe(0n);
  });
  it("rejects values the router cannot produce", () => {
    expect(() => boundFor(-1n, 30, true)).toThrow();
    expect(() => boundFor(1n, 10_001, true)).toThrow();
    expect(() => boundFor(1n, 1.5, true)).toThrow();
  });
  it("agrees with exact rational arithmetic on generated values", () => {
    let seed = 0x1234567n;
    const next = () => (seed = (seed * 6364136223846793005n + 1442695040888963407n) % (1n << 64n));
    for (let i = 0; i < 2_000; i++) {
      const b = next() * next();
      const bps = Number(next() % 10_001n);
      const down = boundFor(b, bps, true);
      const up = boundFor(b, bps, false);
      expect(down * 10_000n <= b * BigInt(10_000 - bps) && (down + 1n) * 10_000n > b * BigInt(10_000 - bps)).toBe(true);
      expect(up * 10_000n >= b * BigInt(10_000 + bps) && (up - 1n) * 10_000n < b * BigInt(10_000 + bps)).toBe(true);
    }
  });
});

describe("margin", () => {
  it("is the bait run's 45 bp past the bound (44.9999 rounded up)", () => {
    expect(marginBps(996503243133298050n, 993513733403898155n, 989029468809798315n, true)).toBe(-45);
  });
  it("rounds headroom down and breaches up, so its sign always matches the outcome", () => {
    expect(marginBps(10_000n, 9_970n, 9_970n, true)).toBe(0); // on the bound is inside
    expect(marginBps(10_000n, 9_970n, 9_969n, true)).toBe(-1);
    expect(marginBps(1_000_000n, 997_000n, 996_999n, true)).toBe(-1); // 0.01 bp past: at least 1
    expect(marginBps(10_000n, 10_030n, 10_031n, false)).toBe(-1);
    expect(marginBps(10_000n, 10_030n, 10_000n, false)).toBe(30);
    expect(marginBps(0n, 0n, 0n, true)).toBe(0);
    expect(marginBps(0n, 0n, -1n, true)).toBe(-1);
    for (const [b, bound, a, exactIn] of [
      [1_000n, 997n, 998n, true],
      [1_000n, 997n, 996n, true],
      [1_000n, 1_003n, 1_002n, false],
      [1_000n, 1_003n, 1_004n, false],
    ] as const) {
      expect(marginBps(b, bound, a, exactIn) >= 0).toBe(withinBound(a, bound, exactIn));
    }
  });
  it("refuses a measurement whose emitted bound disagrees with D-003", () => {
    expect(() => measurementOf({ baseline: 100n, actual: 90n, maxExtraBps: 30, hallmarkVersion: 1, exactInput: true, emittedBound: 98n })).toThrow(/differs/);
    expect(measurementOf({ baseline: 100n, actual: 90n, maxExtraBps: 30, hallmarkVersion: 1, exactInput: true, emittedBound: 99n }).bound).toBe(99n);
  });
});
