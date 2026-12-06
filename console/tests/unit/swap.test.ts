import { describe, expect, it } from "vitest";
import { announcements, type Phase, PREVIEW_MAX_AGE_MS, reduce, stepOf } from "@/features/swap/machine";
import { deadlineFrom, formatToken, parseAmount, scaleFor } from "@/features/swap/present";
import { errorWording, nonConformityWords, outcomeWording, refusalWords } from "@/features/swap/wording";
import type { NonConformity, ProtocolError, Refusal, SwapOutcome, SwapPreview, SwapRequest } from "@/protocol/boundary";
import { createFixtureProtocol, fixtureScenarios } from "@/protocol/fixtures";
import * as data from "@/protocol/fixtures/data";
import { fixturePools, prepared } from "@/protocol/fixtures/previews";

const E = 10n ** 18n;
const ACCOUNT = "0x70997970C51812dc3A010C7d01b50e0d17dc79C8" as const;
const floorBound = (b: bigint, bps: number) => (b * BigInt(10_000 - bps)) / 10_000n;
const ceilBound = (b: bigint, bps: number) => (b * BigInt(10_000 + bps) + 9_999n) / 10_000n;

const req = (over: Partial<SwapRequest> = {}): SwapRequest => ({
  poolId: fixturePools.flat,
  zeroForOne: true,
  mode: "exact-input",
  amount: E,
  limit: 0n,
  recipient: ACCOUNT,
  deadline: 2_000_000_000n,
  account: ACCOUNT,
  ...over,
});

const m = { baseline: 100n, bound: 97n, actual: 98n, maxExtraBps: 30, hallmarkVersion: 1, marginBps: 10 };
const preview = (predicted: SwapOutcome, needsApproval = false): SwapPreview => ({
  source: "fixture",
  chainId: 31337,
  blockNumber: 1n,
  predicted,
  baselineAvailable: true,
  stateHash: `0x${"00".repeat(32)}`,
  ...(needsApproval ? { needsApproval: { token: data.tokens.FXA.address, amount: E } } : {}),
});
const executed: SwapOutcome = { kind: "executed", amountIn: 1n, amountOut: 98n, inputRefund: 0n, measurement: m };

describe("swap state machine", () => {
  const r = req();
  const run = (events: Parameters<typeof reduce>[1][]): Phase => events.reduce(reduce, { name: "editing" } as Phase);

  it("walks the happy path from editing to an outcome decoded after inclusion", () => {
    const p = run([
      { type: "simulate", request: r },
      { type: "simulated", preview: preview(executed), at: 0 },
      { type: "sign" },
      { type: "sent", hash: "0x01" },
      { type: "confirmed", outcome: executed, block: 7n },
    ]);
    expect(p).toMatchObject({ name: "done", hash: "0x01", block: 7n });
  });
  it("simulates again, sending nothing, when the state changed after the preview", () => {
    let p = run([{ type: "simulate", request: r }, { type: "simulated", preview: preview(executed), at: 0 }, { type: "sign" }, { type: "preview-stale" }]);
    expect(p).toEqual({ name: "simulating", request: r, changed: true });
    p = reduce(p, { type: "simulated", preview: preview(executed), at: 1 });
    expect(p).toMatchObject({ name: "simulated", changed: true });
    expect(stepOf(p, 1)).toBe("ready");
    expect(reduce(p, { type: "edit" })).toEqual({ name: "editing" });
    // Only a swap about to be signed can be found stale.
    const simulated = run([{ type: "simulate", request: r }, { type: "simulated", preview: preview(executed), at: 0 }]);
    expect(reduce(simulated, { type: "preview-stale" })).toBe(simulated);
  });
  it("routes through approval and simulates again after it is included", () => {
    let p = run([{ type: "simulate", request: r }, { type: "simulated", preview: preview(executed, true), at: 0 }]);
    expect(stepOf(p, 0)).toBe("needs-approval");
    p = reduce(p, { type: "approve" });
    expect(stepOf(p, 0)).toBe("approving");
    p = reduce(p, { type: "approval-sent", hash: "0x02" });
    p = reduce(p, { type: "approved" });
    expect(p).toMatchObject({ name: "simulating", request: r });
  });
  it("cannot sign without a simulation, or while approval is needed only through approve", () => {
    expect(run([{ type: "sign" }]).name).toBe("editing");
    expect(run([{ type: "simulate", request: r }, { type: "sign" }]).name).toBe("simulating");
  });
  it("blocks sending when the simulation predicts a failure", () => {
    const refused: SwapOutcome = { kind: "failed", error: { kind: "refused", reason: "limit-not-met" } };
    const p = run([{ type: "simulate", request: r }, { type: "simulated", preview: preview(refused), at: 0 }]);
    expect(stepOf(p, 0)).toBe("blocked");
  });
  it("marks a simulation older than a minute as stale", () => {
    const p = run([{ type: "simulate", request: r }, { type: "simulated", preview: preview(executed), at: 0 }]);
    expect(stepOf(p, PREVIEW_MAX_AGE_MS)).toBe("ready");
    expect(stepOf(p, PREVIEW_MAX_AGE_MS + 1)).toBe("stale");
  });
  it("records a rejected signature as a transaction error, keeping the request", () => {
    const p = run([
      { type: "simulate", request: r },
      { type: "simulated", preview: preview(executed), at: 0 },
      { type: "sign" },
      { type: "tx-error", error: { kind: "wallet", message: "Rejected." } },
    ]);
    expect(p).toMatchObject({ name: "tx-error", during: "swap", request: r });
    const a = run([
      { type: "simulate", request: r },
      { type: "simulated", preview: preview(executed, true), at: 0 },
      { type: "approve" },
      { type: "tx-error", error: { kind: "wallet", message: "Rejected." } },
    ]);
    expect(a).toMatchObject({ name: "tx-error", during: "approval" });
  });
  it("ignores edits and new simulations while a transaction is in flight", () => {
    const p = run([{ type: "simulate", request: r }, { type: "simulated", preview: preview(executed), at: 0 }, { type: "sign" }, { type: "sent", hash: "0x03" }]);
    expect(reduce(p, { type: "edit" })).toBe(p);
    expect(reduce(p, { type: "simulate", request: r })).toBe(p);
  });
  it("drops stale results from an abandoned simulation", () => {
    const p = run([{ type: "simulate", request: r }, { type: "edit" }, { type: "simulated", preview: preview(executed), at: 0 }]);
    expect(p.name).toBe("editing");
  });
  it("announces every step except editing", () => {
    for (const [step, text] of Object.entries(announcements)) expect(step === "edit" ? text === "" : text.length > 0).toBe(true);
  });
});

describe("outcome wording (DESIGN_SYSTEM.md section 4)", () => {
  const refusals = Object.keys(refusalWords) as Refusal[];
  const nonConf = Object.keys(nonConformityWords) as NonConformity[];

  it("covers every refusal and non-conformity in the boundary", () => {
    expect(refusals).toHaveLength(12);
    expect(nonConf).toHaveLength(5);
  });
  it("words refusals and non-conformities as warnings, never as violations", () => {
    for (const reason of refusals) {
      const w = errorWording({ kind: "refused", reason });
      expect(w.tone).toBe("warn");
      expect(w.title).toMatch(/^Refused before the swap: /);
      expect(`${w.title} ${w.text}`).not.toMatch(/violation recorded/i);
    }
    for (const reason of nonConf) {
      const w = errorWording({ kind: "non-conforming", reason });
      expect(w.tone).toBe("warn");
      expect(w.title).toMatch(/^Not measured: .*\. Nothing was recorded\.$/);
    }
  });
  it("uses the binding titles for settled outcomes", () => {
    expect(outcomeWording(executed, false)).toMatchObject({ tone: "ok", title: "Executed within the hallmark" });
    const v: SwapOutcome = { kind: "violation-recorded", evidenceHash: "0x00", reporter: ACCOUNT, strikes: 1, measurement: m };
    expect(outcomeWording(v, false)).toMatchObject({ tone: "bad", title: "Violation recorded" });
    const nr: SwapOutcome = { kind: "violation-not-recorded", evidenceHash: "0x00", measurement: m };
    expect(outcomeWording(nr, false)).toMatchObject({ tone: "bad-outline", title: "Violation measured, not recorded" });
  });
  it("words wallet and RPC failures neutrally, without protocol meaning", () => {
    const errors: ProtocolError[] = [
      { kind: "wallet", message: "Rejected." },
      { kind: "rpc", message: "Timeout.", retryable: true },
      { kind: "unknown" },
      { kind: "deployment", reason: "missing-code", message: "No code at the router." },
      { kind: "token", reason: "insufficient-balance" },
      { kind: "token", reason: "transfer-failed" },
      { kind: "invalid-request", message: "Unknown pool." },
    ];
    for (const e of errors) {
      const w = errorWording(e);
      expect(w.tone).toBe("neutral");
      expect(`${w.title} ${w.text}`).not.toMatch(/violation recorded|refused before/i);
    }
  });
  it("always words a simulation as a prediction", () => {
    const outcomes: SwapOutcome[] = [
      executed,
      { kind: "violation-recorded", evidenceHash: "0x00", reporter: ACCOUNT, strikes: 1, measurement: m },
      { kind: "violation-not-recorded", evidenceHash: "0x00", measurement: m },
      { kind: "failed", error: { kind: "refused", reason: "meter-cap" } },
    ];
    for (const o of outcomes) {
      const w = outcomeWording(o, true);
      expect(w.title).toMatch(/^Simulation: /);
      expect(w.title).not.toMatch(/^Simulation: (executed|violation recorded)/i);
    }
    expect(outcomeWording(outcomes[1]!, true).text).toMatch(/move no tokens/);
  });
});

describe("swap presentation helpers", () => {
  it("parses decimal amounts into base units, rejecting excess precision", () => {
    expect(parseAmount("1.5", 18)).toBe(1_500_000_000_000_000_000n);
    expect(parseAmount("1000", 6)).toBe(1_000_000_000n);
    expect(parseAmount(" 2 ", 6)).toBe(2_000_000n);
    expect(parseAmount("0.0000001", 6)).toBeNull();
    expect(parseAmount("1e3", 18)).toBeNull();
    expect(parseAmount("-1", 18)).toBeNull();
    expect(parseAmount("", 18)).toBeNull();
  });
  it("formats token amounts without trailing zeros", () => {
    expect(formatToken(1_500_000_000_000_000_000n, data.tokens.FXA)).toBe("1.5 FXA");
    expect(formatToken(2_481_032_285n, data.tokens.FXU)).toBe("2,481.032285 FXU");
  });
  it("builds an increasing scale domain around the values", () => {
    const s = scaleFor([0.99, 0.993, 0.996]);
    expect(s.domain[0]).toBeLessThan(0.99);
    expect(s.domain[1]).toBeGreaterThan(0.996);
    expect(s.ticks).toHaveLength(3);
  });
  it("computes the deadline in whole seconds from the client clock", () => {
    expect(deadlineFrom(1_000_500, 20)).toBe(1_000n + 1_200n);
  });
});

describe("fixture swap previews", () => {
  it("follow D-003 and agree on the sign of the margin", () => {
    for (const p of prepared) {
      if (p.outcome.kind === "failed") continue;
      const x = p.outcome.measurement;
      const exactInput = p.mode === "exact-input";
      expect(x.bound).toBe(exactInput ? floorBound(x.baseline, x.maxExtraBps) : ceilBound(x.baseline, x.maxExtraBps));
      const inside = exactInput ? x.actual >= x.bound : x.actual <= x.bound;
      expect(x.marginBps >= 0).toBe(inside);
      expect(p.outcome.kind === "executed").toBe(inside);
    }
  });
  it("match the steady hook's DevStack measurement for the 1 FXA flat-fee swap", () => {
    const o = prepared[0]!.outcome;
    expect(o.kind === "executed" && o.measurement.baseline).toBe(996503243133298050n);
    expect(o.kind === "executed" && o.measurement.bound).toBe(993513733403898155n);
  });
  it("use the hallmark in force for each hook and direction", () => {
    for (const p of prepared) {
      if (p.outcome.kind === "failed") continue;
      const pool = data.pools.find((x) => x.poolId === p.pool)!;
      const h = data.hooks.find((x) => x.hook === pool.hook)!.activeHallmark!;
      expect(p.outcome.measurement.maxExtraBps).toBe(p.zeroForOne ? h.maxExtraBps0to1 : h.maxExtraBps1to0);
      expect(p.outcome.measurement.hallmarkVersion).toBe(h.version);
    }
  });
});

describe("fixture adapter, swap methods", () => {
  it("requires an approval, then none once the approval is built", async () => {
    const p = createFixtureProtocol("default");
    const first = await p.previewSwap(req());
    expect(first.needsApproval).toEqual({ token: data.tokens.FXA.address, amount: E });
    const tx = p.buildApproval(data.tokens.FXA.address, E);
    expect(tx).toEqual({ to: data.tokens.FXA.address, data: "0x", value: 0n });
    expect((await p.previewSwap(req())).needsApproval).toBeUndefined();
  });
  it("refuses when the trader's own limit is not met", async () => {
    const p = createFixtureProtocol("default");
    const out = await p.previewSwap(req({ limit: E }));
    expect(out.predicted).toMatchObject({ kind: "failed", error: { kind: "refused", reason: "limit-not-met" } });
  });
  it("pre-checks unsupported pools and zero amounts", async () => {
    const p = createFixtureProtocol("default");
    const native = data.pools.find((x) => x.unsupportedReason === "native-currency")!;
    expect((await p.previewSwap(req({ poolId: native.poolId }))).predicted).toMatchObject({ error: { reason: "unsupported-currency" } });
    const fee = data.pools.find((x) => x.unsupportedReason === "static-fee-above-hallmark")!;
    expect((await p.previewSwap(req({ poolId: fee.poolId }))).predicted).toMatchObject({ error: { kind: "non-conforming", reason: "pool-fee-above-hallmark" } });
    expect((await p.previewSwap(req({ amount: 0n }))).predicted).toMatchObject({ error: { reason: "zero-amount" } });
  });
  it("names the trader as reporter by default, and the chosen reporter otherwise", async () => {
    const p = createFixtureProtocol("default");
    const v = req({ poolId: fixturePools.dynamic, amount: 5n * E });
    expect((await p.previewSwap(v)).predicted).toMatchObject({ kind: "violation-recorded", reporter: ACCOUNT });
    const other = "0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC" as const;
    expect((await p.previewSwap({ ...v, reporter: other })).predicted).toMatchObject({ reporter: other });
  });
  it("predicts a violation that is not recorded in the recording-fails scenario", async () => {
    const p = createFixtureProtocol("recording-fails");
    const out = await p.previewSwap(req({ poolId: fixturePools.dynamic, amount: 5n * E }));
    expect(out.predicted.kind).toBe("violation-not-recorded");
  });
  it("reports no baseline in the call-only scenario", async () => {
    expect((await createFixtureProtocol("call-only").previewSwap(req())).baselineAvailable).toBe(false);
  });
  it("fails the simulation for amounts without a prepared result, instead of inventing one", async () => {
    await expect(createFixtureProtocol("default").previewSwap(req({ amount: 7n * E }))).rejects.toMatchObject({ kind: "rpc" });
  });
  it("decodes the swap it last built, and a reverted receipt as a failure", async () => {
    const p = createFixtureProtocol("default");
    expect(p.buildSwap(req())).toEqual({ to: data.network.contracts.router, data: "0x", value: 0n });
    expect((await p.decodeSwapReceipt({ logs: [], status: "success", blockNumber: 1n }, req())).kind).toBe("executed");
    expect((await p.decodeSwapReceipt({ logs: [], status: "reverted", blockNumber: 1n }, req())).kind).toBe("failed");
  });
  it("marks a preview stale once the fixture allowance changes", async () => {
    const p = createFixtureProtocol("default");
    const r = req();
    const before = await p.previewSwap(r);
    expect(await p.isPreviewCurrent(r, before)).toBe(true);
    p.buildApproval(before.needsApproval!.token, before.needsApproval!.amount);
    expect(await p.isPreviewCurrent(r, before)).toBe(false);
  });
  it("recognizes a wallet rejection anywhere in the cause chain", () => {
    const p = createFixtureProtocol("default");
    expect(p.decodeError({ name: "X", cause: { code: 4001 } }).kind).toBe("wallet");
    expect(p.decodeError(new Error("socket hang up")).kind).toBe("rpc");
  });
  it("lists the new scenarios", () => {
    expect(Object.keys(fixtureScenarios)).toEqual(expect.arrayContaining(["recording-fails", "call-only"]));
  });
});
