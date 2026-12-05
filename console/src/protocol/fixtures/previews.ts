// Prepared swap previews for fixture mode (F6). The fixture adapter computes nothing: every measurement below was
// computed offline with the D-003 formula and is checked by tests/unit/swap.test.ts. Requests that match no entry
// get an explicit "no fixture prepared" failure instead of an invented result.
import type { Hash, Measurement, SwapOutcome } from "../boundary";
import { hooks, pools } from "./data";

const E = 10n ** 18n;
const poolOf = (label: string) => pools.find((p) => p.supported && hooks.find((h) => h.hook === p.hook)?.label === label)!.poolId;

export const fixturePools = {
  flat: poolOf("flat-fee"), // FXA / FXB, hallmark 30 bp both directions
  dynamic: poolOf("dynamic-fee"), // FXA / FXU (6 decimals), hallmark 25 bp from 0 to 1
  winding: poolOf("winding-down"), // FXB / FXU, hallmark 20 bp
};

const m = (baseline: bigint, bound: bigint, actual: bigint, maxExtraBps: number, hallmarkVersion: number, marginBps: number): Measurement => ({
  baseline,
  bound,
  actual,
  maxExtraBps,
  hallmarkVersion,
  marginBps,
});

export interface Prepared {
  pool: Hash;
  zeroForOne: boolean;
  mode: "exact-input" | "exact-output";
  amount: bigint;
  outcome: SwapOutcome;
}

const executedIn = (amountIn: bigint, x: Measurement): SwapOutcome => ({ kind: "executed", amountIn, amountOut: x.actual, inputRefund: 0n, measurement: x });

export const prepared: Prepared[] = [
  { pool: fixturePools.flat, zeroForOne: true, mode: "exact-input", amount: E, outcome: executedIn(E, m(996503243133298050n, 993513733403898155n, 995506739890164751n, 30, 1, 19)) },
  { pool: fixturePools.flat, zeroForOne: true, mode: "exact-input", amount: (3n * E) / 2n, outcome: executedIn((3n * E) / 2n, m(1494700821430117213n, 1490216718965826861n, 1491412479622970955n, 30, 1, 8)) },
  { pool: fixturePools.flat, zeroForOne: false, mode: "exact-input", amount: E, outcome: executedIn(E, m(996498120771400331n, 993508626409086130n, 995103023402320370n, 30, 1, 15)) },
  { pool: fixturePools.flat, zeroForOne: true, mode: "exact-input", amount: 500n * E, outcome: { kind: "failed", error: { kind: "refused", reason: "meter-cap", detail: { maxCrossings: 64 } } } },
  { pool: fixturePools.dynamic, zeroForOne: true, mode: "exact-input", amount: (5n * E) / 2n, outcome: executedIn((5n * E) / 2n, m(2487250412n, 2481032285n, 2481032285n, 25, 2, 0)) },
  {
    pool: fixturePools.dynamic,
    zeroForOne: true,
    mode: "exact-input",
    amount: 5n * E,
    outcome: { kind: "violation-recorded", evidenceHash: `0x${"5e".repeat(32)}`, reporter: "0x0000000000000000000000000000000000000000", strikes: 1, measurement: m(4973101883n, 4960669128n, 4938290169n, 25, 2, -45) },
  },
  { pool: fixturePools.dynamic, zeroForOne: true, mode: "exact-input", amount: 3n * E, outcome: { kind: "failed", error: { kind: "non-conforming", reason: "swap-failed" } } },
  {
    pool: fixturePools.dynamic,
    zeroForOne: true,
    mode: "exact-output",
    amount: 1_000_000_000n,
    outcome: { kind: "executed", amountIn: 1006332482617342886n, amountOut: 1_000_000_000n, inputRefund: 0n, measurement: m(1005126331020118744n, 1007639146847669041n, 1006332482617342886n, 25, 2, 13) },
  },
  { pool: fixturePools.winding, zeroForOne: true, mode: "exact-input", amount: E, outcome: executedIn(E, m(999488310n, 997489333n, 998888617n, 20, 1, 14)) },
];

/** Amounts with prepared results, for the hint shown in fixture mode. */
export function preparedAmounts(pool: Hash, zeroForOne: boolean, mode: Prepared["mode"]): bigint[] {
  return prepared.filter((p) => p.pool === pool && p.zeroForOne === zeroForOne && p.mode === mode).map((p) => p.amount);
}
