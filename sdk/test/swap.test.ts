import { decodeFunctionData, encodeAbiParameters, encodeEventTopics, type Hex } from "viem";
import { describe, expect, it } from "vitest";
import { erc20Abi, registryAbi, routerAbi } from "../src/abi.js";
import { MAX_SQRT_PRICE, MIN_SQRT_PRICE } from "../src/index.js";
import { checkRequest, encodeApproval, encodeSwap, outcomeFromLogs, type PoolKey } from "../src/swap.js";
import type { SwapRequest } from "../src/types.js";

const A = (n: number) => `0x${n.toString(16).padStart(40, "0")}` as const;
const addresses = { router: A(1), registry: A(2), vault: A(3) };
const key: PoolKey = { currency0: A(10), currency1: A(11), fee: 3000, tickSpacing: 60, hooks: A(0x44) };
const poolId = `0x${"aa".repeat(32)}` as const;
const req = (o: Partial<SwapRequest> = {}): SwapRequest => ({ poolId, zeroForOne: true, mode: "exact-input", amount: 100n, limit: 1n, recipient: A(20), deadline: 999n, account: A(20), ...o });
const hallmark = { version: 3, maxLpFeePips: 3000, maxExtraBps0to1: 30, maxExtraBps1to0: 40 };

const log = (address: Hex, abi: readonly unknown[], eventName: string, args: Record<string, unknown>, logIndex = 0) => {
  const ev = (abi as { type: string; name: string; inputs: { indexed?: boolean; name: string; type: string; components?: unknown }[] }[]).find((x) => x.type === "event" && x.name === eventName)!;
  const topics = (encodeEventTopics as (p: unknown) => Hex[])({ abi, eventName, args });
  const data = encodeAbiParameters(ev.inputs.filter((i) => !i.indexed) as never, ev.inputs.filter((i) => !i.indexed).map((i) => args[i.name]) as never);
  return { address, topics, data, logIndex };
};
const executed = (o: Partial<Record<string, unknown>> = {}) =>
  log(addresses.router, routerAbi, "GuardedSwapExecuted", { poolId, hook: key.hooks, trader: A(20), amountIn: 100n, amountOut: 99n, inputRefund: 0n, baselineAmount: 100n, ...o }, 5);
const evidence = { poolId, hook: key.hooks, zeroForOne: true, amountSpecified: -100n, sqrtPriceLimitX96: 1n, hookDataHash: `0x${"00".repeat(32)}`, hallmarkVersion: 3, maxLpFeePips: 3000, maxExtraBps: 30, baselineAmount: 10_000n, actualAmount: 9_900n, boundAmount: 9_970n, meterVersion: 1 };
const ev = `0x${"ee".repeat(32)}` as const;
const detected = log(addresses.router, routerAbi, "ViolationDetected", { poolId, hook: key.hooks, reporter: A(30), evidenceHash: ev, evidence }, 1);
const recorded = log(addresses.registry, registryAbi, "ViolationRecorded", { hook: key.hooks, reporter: A(30), evidenceHash: ev, strikes: 2 }, 2);
const failed = log(addresses.router, routerAbi, "ViolationRecordingFailed", { hook: key.hooks, evidenceHash: ev }, 2);
const at = async () => hallmark;

describe("encoding", () => {
  it("applies the sign convention and the default price limit per direction", () => {
    const d = decodeFunctionData({ abi: routerAbi, data: encodeSwap(req(), key) });
    const p = d.args[0] as { amountSpecified: bigint; sqrtPriceLimitX96: bigint; reporter: string; limitAmount: bigint; hookData: string };
    expect(p).toMatchObject({ amountSpecified: -100n, sqrtPriceLimitX96: MIN_SQRT_PRICE + 1n, reporter: "0x0000000000000000000000000000000000000000", limitAmount: 1n, hookData: "0x" });
    const out = decodeFunctionData({ abi: routerAbi, data: encodeSwap(req({ mode: "exact-output", zeroForOne: false, reporter: A(30) }), key) }).args[0] as typeof p;
    expect(out).toMatchObject({ amountSpecified: 100n, sqrtPriceLimitX96: MAX_SQRT_PRICE - 1n });
    expect(out.reporter.toLowerCase()).toBe(A(30));
  });
  it("approves the router for exactly the amount", () => {
    const tx = encodeApproval(A(10), A(1), 5n);
    expect(tx.to.toLowerCase()).toBe(A(10));
    expect(decodeFunctionData({ abi: erc20Abi, data: tx.data }).args).toEqual(["0x0000000000000000000000000000000000000001", 5n]);
  });
  it("rejects malformed requests", () => {
    for (const bad of [{ poolId: "0x12" }, { recipient: "0x1" }, { account: "nope" }, { amount: -1n }, { mode: "both" }, { reporter: "0x2" }, { sqrtPriceLimitX96: 1n << 160n }]) {
      expect(() => checkRequest(req(bad as never))).toThrow();
    }
  });
});

describe("outcomes from logs", () => {
  it("executed: measures against the hallmark in force for the direction", async () => {
    const o = await outcomeFromLogs([executed({ amountOut: 9_980n, baselineAmount: 10_000n })], req(), addresses, at);
    expect(o).toEqual({ kind: "executed", amountIn: 100n, amountOut: 9_980n, inputRefund: 0n, measurement: { baseline: 10_000n, bound: 9_970n, actual: 9_980n, maxExtraBps: 30, hallmarkVersion: 3, marginBps: 10 } });
  });
  it("executed exact output: actual is the input net of any refund", async () => {
    const o = await outcomeFromLogs([executed({ amountIn: 0n, amountOut: 100n, inputRefund: 5n, baselineAmount: 10n })], req({ mode: "exact-output", zeroForOne: false }), addresses, at);
    expect(o).toMatchObject({ kind: "executed", measurement: { actual: -5n, bound: 11n, maxExtraBps: 40 } });
  });
  it("refuses to report an executed swap outside the bound it computed", async () => {
    await expect(outcomeFromLogs([executed({ amountOut: 9_000n, baselineAmount: 10_000n })], req(), addresses, at)).rejects.toMatchObject({ kind: "unknown" });
  });
  it("violation-recorded needs ViolationDetected and the registry's ViolationRecorded", async () => {
    expect(await outcomeFromLogs([detected, recorded], req(), addresses, at)).toMatchObject({ kind: "violation-recorded", reporter: A(30), strikes: 2, evidenceHash: ev, measurement: { marginBps: -70 } });
    await expect(outcomeFromLogs([detected], req(), addresses, at)).rejects.toMatchObject({ kind: "unknown" });
  });
  it("violation-not-recorded only with ViolationRecordingFailed", async () => {
    expect(await outcomeFromLogs([detected, failed], req(), addresses, at)).toMatchObject({ kind: "violation-not-recorded", evidenceHash: ev });
  });
  it("ignores events from other contracts and other pools, and rejects ambiguous receipts", async () => {
    expect(await outcomeFromLogs([{ ...executed(), address: A(99) }], req(), addresses, at)).toBeNull();
    expect(await outcomeFromLogs([executed({ poolId: `0x${"bb".repeat(32)}` })], req(), addresses, at)).toBeNull();
    await expect(outcomeFromLogs([executed(), executed()], req(), addresses, at)).rejects.toBeTruthy();
    // A registry ViolationRecorded alone (not from this router's swap) is not a violation outcome.
    expect(await outcomeFromLogs([recorded], req(), addresses, at)).toBeNull();
  });
});
