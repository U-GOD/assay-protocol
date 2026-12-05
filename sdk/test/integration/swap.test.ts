// Guarded swaps through the real AssayRouter: previews, execution, receipt decoding and every failure class that
// can be produced on the local stack. Preview and receipt are compared, so the decoded outcome is the router's.
import { encodeFunctionData, parseAbi, toFunctionSelector } from "viem";
import { describe, expect, it } from "vitest";
import { MAX_SQRT_PRICE } from "../../src/index.js";
import { balanceOf, call, E18, execute, isolate, manifest, OPERATOR, OTHER, publicClient, request, sdk, send, setHookFee, testClient, TRADER, wallet, chain } from "./chain.js";

isolate();
const { steady, bait } = manifest.hooks;
const t0 = manifest.tokens.token0;
const t1 = manifest.tokens.token1;
const Q96 = 1n << 96n;

describe("executed swaps", () => {
  it("previews, approves exactly, executes, and decodes the same outcome from the receipt", async () => {
    const p = sdk();
    const r = request();
    const preview = await p.previewSwap(r);
    expect(preview).toMatchObject({ source: "chain", chainId: 31337, baselineAvailable: true, needsApproval: { token: t0, amount: E18 } });
    expect(preview.predicted.kind).toBe("executed");
    if (preview.predicted.kind !== "executed") return;
    // Values the router computes on this stack (DEVSTACK.md section 5 lists the same baseline and bound).
    expect(preview.predicted.measurement).toMatchObject({ baseline: 996503243133298050n, bound: 993513733403898155n, maxExtraBps: 30, hallmarkVersion: 1 });
    expect(preview.predicted.measurement.marginBps).toBeGreaterThanOrEqual(0);

    const before = await balanceOf(t1, TRADER);
    const approval = p.buildApproval(preview.needsApproval!.token, preview.needsApproval!.amount);
    expect(approval.to).toBe(t0);
    await send(approval, TRADER);
    expect(await p.isPreviewCurrent(r, preview)).toBe(false); // the allowance changed
    const again = await p.previewSwap(r);
    expect(again.needsApproval).toBeUndefined();
    expect(again.predicted).toEqual(preview.predicted);
    expect(await p.isPreviewCurrent(r, again)).toBe(true);

    const receipt = await send(p.buildSwap(r), TRADER);
    const outcome = await p.decodeSwapReceipt(receipt, r);
    expect(outcome).toEqual(again.predicted);
    if (outcome.kind !== "executed") return;
    expect((await balanceOf(t1, TRADER)) - before).toBe(outcome.amountOut);
    expect((await p.getTokenState(t0, TRADER)).allowance).toBe(0n); // exactly the amount was approved and used
  });

  it("exact output: approves the limit, measures the input against a ceil bound", async () => {
    const p = sdk();
    const r = request({ zeroForOne: false, mode: "exact-output", amount: E18, limit: 2n * E18 });
    const { preview, outcome } = await execute(p, r);
    expect(preview.needsApproval).toEqual({ token: t1, amount: 2n * E18 });
    expect(outcome.kind).toBe("executed");
    if (outcome.kind !== "executed") return;
    expect(outcome.amountOut).toBe(E18);
    expect(outcome.measurement.actual).toBe(outcome.amountIn);
    expect(outcome.measurement.bound).toBeGreaterThanOrEqual(outcome.measurement.baseline);
    expect(outcome.measurement.actual).toBeLessThanOrEqual(outcome.measurement.bound);
    expect(outcome).toEqual({ ...preview.predicted });
  });

  it("decodes the hallmark in force at the swap: a tightening in the same block, before the swap", async () => {
    const p = sdk();
    const r = request();
    await send(p.buildApproval(t0, E18), TRADER);
    await p.previewSwap(r); // reads the pool key
    await testClient.setAutomine(false);
    const tighten = encodeFunctionData({ abi: parseAbi(["function proposeHallmark(address hook, (uint24,uint16,uint16,uint32) hallmark)"]), functionName: "proposeHallmark", args: [steady.address, [3000, 20, 20, 0]] });
    await wallet.sendTransaction({ account: OPERATOR, to: manifest.contracts.registry!, data: tighten, chain, gas: 500_000n });
    const hash = await wallet.sendTransaction({ account: TRADER, ...p.buildSwap(r), chain, gas: 3_000_000n });
    await testClient.mine({ blocks: 1 });
    await testClient.setAutomine(true);
    const receipt = await publicClient.waitForTransactionReceipt({ hash });
    const outcome = await p.decodeSwapReceipt(receipt, r);
    expect(outcome).toMatchObject({ kind: "executed", measurement: { maxExtraBps: 20, hallmarkVersion: 2 } });
  });

  it("decodes the hallmark in force at the swap: a loosening that took effect at its ETA without an event", async () => {
    const p = sdk();
    await call(manifest.contracts.registry!, "function proposeHallmark(address hook, (uint24,uint16,uint16,uint32) hallmark)", "proposeHallmark", [steady.address, [3000, 45, 45, 0]]);
    await testClient.increaseTime({ seconds: 2 * 24 * 3600 });
    await testClient.mine({ blocks: 1 });
    const { outcome } = await execute(p, request());
    expect(outcome).toMatchObject({ kind: "executed", measurement: { maxExtraBps: 45, hallmarkVersion: 2 } });
  });
});

describe("violations", () => {
  it("predicts a clean violation before signing, then decodes it from the receipt", async () => {
    const p = sdk();
    await setHookFee(bait.address, 75n);
    const r = request({ poolId: bait.poolId });
    const before = await balanceOf(t1, TRADER);
    const { preview, outcome } = await execute(p, r);
    expect(preview.predicted).toMatchObject({ kind: "violation-recorded", reporter: TRADER, strikes: 1 });
    expect(outcome).toEqual(preview.predicted);
    if (outcome.kind !== "violation-recorded") return;
    expect(outcome.measurement).toMatchObject({ baseline: 996503243133298050n, bound: 993513733403898155n, maxExtraBps: 30, hallmarkVersion: 1, marginBps: -45 });
    expect(outcome.measurement.actual).toBeLessThan(outcome.measurement.bound);
    expect(await balanceOf(t1, TRADER)).toBe(before); // the swap was undone: no tokens moved

    const hook = (await p.listHooks()).find((h) => h.label === "bait")!;
    expect(hook).toMatchObject({ status: "suspended", strikes: 1, guardable: false, bondWei: 0n });
    const detail = (await p.getHook(bait.address))!;
    expect(detail.bond.reporter).toBe(TRADER);
    expect(detail.bond.settleableAt).toBe(detail.bond.frozenAt! + 86_400n);
    expect(detail.reinstateAt).toBe(detail.suspendedAt! + 2n * 86_400n);
    expect((await p.listPools({ hook: bait.address }))[0]).toMatchObject({ supported: false, unsupportedReason: "hook-not-guardable" });
    expect((await p.previewSwap(r)).predicted).toEqual({ kind: "failed", error: { kind: "refused", reason: "hook-not-active" } });
  });

  it("names the chosen reporter as bounty recipient, and settles the frozen bond after the delay", async () => {
    const p = sdk();
    await setHookFee(bait.address, 75n);
    const { outcome } = await execute(p, request({ poolId: bait.poolId, reporter: OTHER }));
    expect(outcome).toMatchObject({ kind: "violation-recorded", reporter: OTHER });
    await testClient.increaseTime({ seconds: 86_400 });
    await testClient.mine({ blocks: 1 });
    await send(p.buildSettle(bait.address), TRADER);
    expect(await p.getClaimable(OTHER)).toBe(E18 / 5n); // BOUNTY_BPS 20%
    const ev = await p.listEvents({ hook: bait.address, types: ["settled", "frozen", "violation"] });
    expect(ev.map((e) => e.type)).toEqual(["settled", "frozen", "violation"]);
  });

  it("reports a measured violation that the registry did not record", async () => {
    // Validate and read pools first: the stub below breaks the wiring check (vault.registry() reverts).
    const p = sdk();
    await p.listPools();
    // Replace the vault's code with a stub whose isBonded returns true and every other call reverts, so the
    // registry's recordViolation (which calls vault.onViolation) fails inside the router's try/catch.
    const sel = toFunctionSelector("isBonded(address)").slice(2);
    const stub = `0x60003560e01c63${sel}1460135760008 0fd5b60016000526020 6000f3`.replace(/ /g, "") as `0x${string}`;
    await testClient.setCode({ address: manifest.contracts.vault!, bytecode: stub });
    await setHookFee(bait.address, 75n);
    const { preview, outcome } = await execute(p, request({ poolId: bait.poolId }));
    expect(preview.predicted.kind).toBe("violation-not-recorded");
    expect(outcome).toEqual(preview.predicted);
  });
});

describe("refusals and non-conforming swaps (predicted, never violations)", () => {
  const cases: [string, () => Promise<unknown>, Parameters<typeof request>[0], unknown][] = [
    ["deadline passed", async () => {}, { deadline: 1n }, { kind: "refused", reason: "deadline-expired" }],
    ["own limit not met", async () => {}, { limit: E18 }, { kind: "refused", reason: "limit-not-met" }],
    ["zero amount", async () => {}, { amount: 0n }, { kind: "refused", reason: "zero-amount" }],
    ["zero recipient", async () => {}, { recipient: "0x0000000000000000000000000000000000000000" }, { kind: "refused", reason: "invalid-recipient" }],
    ["price limit on the wrong side", async () => {}, { sqrtPriceLimitX96: MAX_SQRT_PRICE - 1n }, { kind: "refused", reason: "meter-price-limit" }],
    ["baseline cannot fill before the price limit", async () => {}, { amount: 1000n * E18, sqrtPriceLimitX96: Q96 - (1n << 80n) }, { kind: "non-conforming", reason: "baseline-partial-fill" }],
    [
      "code changed since registration",
      async () => {
        const code = (await publicClient.getCode({ address: steady.address }))!;
        await testClient.setCode({ address: steady.address, bytecode: `${code}00` });
      },
      {},
      { kind: "refused", reason: "code-hash-mismatch" },
    ],
    [
      "bond no longer counts (unbonding past its delay)",
      async () => {
        await call(manifest.contracts.vault!, "function beginUnbond(address hook)", "beginUnbond", [steady.address]);
        await testClient.increaseTime({ seconds: 3 * 86_400 });
        await testClient.mine({ blocks: 1 });
      },
      {},
      { kind: "refused", reason: "not-bonded" },
    ],
    ["hook reverts inside the swap", async () => setHookFee(steady.address, 1n << 250n), {}, { kind: "non-conforming", reason: "swap-failed" }],
  ];
  for (const [name, prepare, over, error] of cases) {
    it(name, async () => {
      await prepare();
      const preview = await sdk().previewSwap(request(over));
      expect(preview.predicted).toMatchObject({ kind: "failed", error });
    });
  }

  it("static pool fee above the hallmark, and native ETH pools", async () => {
    const init = "function initialize((address,address,uint24,int24,address) key, uint160 sqrtPriceX96) returns (int24)";
    await call(manifest.contracts.poolManager!, init, "initialize", [[t0, t1, 10_000, 60, steady.address], Q96]);
    await call(manifest.contracts.poolManager!, init, "initialize", [["0x0000000000000000000000000000000000000000", t0, 3000, 60, steady.address], Q96]);
    const p = sdk();
    const pools = await p.listPools({ hook: steady.address });
    const feePool = pools.find((x) => x.fee.staticPips === 10_000)!;
    const native = pools.find((x) => x.currency0.symbol === "ETH")!;
    expect((await p.previewSwap(request({ poolId: feePool.poolId }))).predicted).toMatchObject({ error: { kind: "non-conforming", reason: "pool-fee-above-hallmark" } });
    expect((await p.previewSwap(request({ poolId: native.poolId }))).predicted).toMatchObject({ error: { kind: "refused", reason: "unsupported-currency" } });
  });

  it("insufficient balance is a token failure, not a protocol outcome", async () => {
    const r = request({ account: "0x976EA74026E726554dB657fA54763abd0C3a0aa9", recipient: "0x976EA74026E726554dB657fA54763abd0C3a0aa9" }); // Anvil account 6, not funded by DevStack
    const preview = await sdk().previewSwap(r);
    expect(preview.predicted).toMatchObject({ kind: "failed", error: { kind: "token", reason: "insufficient-balance" } });
  });

  it("rejects malformed requests and unknown pools without simulating", async () => {
    const p = sdk();
    await expect(p.previewSwap(request({ recipient: "0x12" as never }))).rejects.toMatchObject({ kind: "invalid-request" });
    await expect(p.previewSwap(request({ poolId: `0x${"ab".repeat(32)}` }))).rejects.toMatchObject({ kind: "invalid-request" });
    expect(() => sdk().buildSwap(request())).toThrow(/Unknown pool/);
  });
});

describe("stale previews and failed transactions", () => {
  it("detects that another swap moved the pool after the preview", async () => {
    const p = sdk();
    await send(p.buildApproval(t0, E18), TRADER);
    const r = request();
    const preview = await p.previewSwap(r);
    expect(await p.isPreviewCurrent(r, preview)).toBe(true);
    await execute(sdk(), request({ account: OTHER, recipient: OTHER }));
    expect(await p.isPreviewCurrent(r, preview)).toBe(false);
  });

  it("detects that the hook's state changed after the preview", async () => {
    const p = sdk();
    const r = request();
    const preview = await p.previewSwap(r);
    await call(manifest.contracts.registry!, "function proposeHallmark(address hook, (uint24,uint16,uint16,uint32) hallmark)", "proposeHallmark", [steady.address, [3000, 20, 20, 0]]);
    expect(await p.isPreviewCurrent(r, preview)).toBe(false);
  });

  it("decodes a reverted transaction as a failure, and a failed send through decodeError", async () => {
    const p = sdk();
    const r = request({ deadline: 1n });
    await p.previewSwap(r);
    await send(p.buildApproval(t0, E18), TRADER);
    const reverted = await send(p.buildSwap(r), TRADER, 3_000_000n); // explicit gas: no estimate, sent anyway
    expect(reverted.status).toBe("reverted");
    expect(await p.decodeSwapReceipt(reverted, r)).toEqual({ kind: "failed", error: { kind: "unknown" } });
    // A browser wallet estimates gas before signing; the estimate's error carries the revert data.
    const tx = p.buildSwap(r);
    const estimate = await publicClient.estimateGas({ account: TRADER, to: tx.to, data: tx.data }).catch((e: unknown) => e);
    expect(p.decodeError(estimate)).toEqual({ kind: "refused", reason: "deadline-expired" });
    const viaCall = await publicClient.call({ account: TRADER, to: tx.to, data: tx.data }).catch((e: unknown) => e);
    expect(p.decodeError(viaCall)).toEqual({ kind: "refused", reason: "deadline-expired" });
  });
});
