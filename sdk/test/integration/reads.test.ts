// Hooks, pools, token state and totals read from the DevStack deployment.
import { describe, expect, it } from "vitest";
import { call, E18, isolate, manifest, OPERATOR, sdk, send, TRADER } from "./chain.js";

isolate();
const { steady, bait } = manifest.hooks;
const t0 = manifest.tokens.token0;
const t1 = manifest.tokens.token1;
const initialize = "function initialize((address,address,uint24,int24,address) key, uint160 sqrtPriceX96) returns (int24)";
const Q96 = 1n << 96n;

describe("listHooks and getHook", () => {
  it("lists both DevStack hooks as active and guardable, with hallmark and bond from the chain", async () => {
    const hooks = await sdk().listHooks();
    expect(hooks.map((h) => h.label).sort()).toEqual(["bait", "steady"]);
    for (const h of hooks) {
      expect(h).toMatchObject({
        source: "chain",
        chainId: 31337,
        operator: OPERATOR,
        status: "active",
        strikes: 0,
        guardable: true,
        activeHallmark: { version: 1, maxLpFeePips: 3000, maxExtraBps0to1: 30, maxExtraBps1to0: 30 },
        bondWei: E18,
      });
      expect(h.pendingLoosening).toBeUndefined();
    }
  });

  it("returns hook detail with permissions decoded from the address, and null for an unregistered hook", async () => {
    const p = sdk();
    const h = await p.getHook(steady.address);
    expect(h).toMatchObject({ hook: steady.address, codeMatches: true, permissions: { flags: ["afterSwap", "afterSwapReturnDelta"], rejected: [] }, bond: { amountWei: E18 } });
    expect(h?.bond.frozenAt).toBeUndefined();
    expect(await p.getHook("0x0000000000000000000000000000000000000044")).toBeNull();
    await expect(p.getHook("0x1234" as never)).rejects.toMatchObject({ kind: "invalid-request" });
  });

  it("shows a queued loosening, and the effective hallmark after its ETA", async () => {
    await call(manifest.contracts.registry!, "function proposeHallmark(address hook, (uint24,uint16,uint16,uint32) hallmark)", "proposeHallmark", [steady.address, [3000, 50, 50, 0]]);
    let h = (await sdk().listHooks()).find((x) => x.label === "steady")!;
    expect(h.activeHallmark?.maxExtraBps0to1).toBe(30);
    expect(h.pendingLoosening?.hallmark).toEqual({ version: 2, maxLpFeePips: 3000, maxExtraBps0to1: 50, maxExtraBps1to0: 50 });
    const { testClient } = await import("./chain.js");
    await testClient.increaseTime({ seconds: 2 * 24 * 3600 });
    await testClient.mine({ blocks: 1 });
    h = (await sdk().listHooks()).find((x) => x.label === "steady")!;
    expect(h.activeHallmark).toEqual({ version: 2, maxLpFeePips: 3000, maxExtraBps0to1: 50, maxExtraBps1to0: 50 });
    expect(h.pendingLoosening).toBeUndefined();
  });
});

describe("listPools", () => {
  it("lists the two DevStack pools with token metadata read from the chain", async () => {
    const pools = await sdk().listPools();
    expect(pools).toHaveLength(2);
    for (const p of pools) {
      expect(p).toMatchObject({
        currency0: { address: t0, symbol: "DEMA", decimals: 18 },
        currency1: { address: t1, symbol: "DEMB", decimals: 18 },
        fee: { dynamic: false, staticPips: 3000 },
        tickSpacing: 60,
        supported: true,
      });
    }
    expect(pools.map((p) => p.poolId).sort()).toEqual([steady.poolId, bait.poolId].sort());
    expect(await sdk().listPools({ hook: bait.address })).toHaveLength(1);
  });

  it("marks pools the router would refuse, in the router's order", async () => {
    const pm = manifest.contracts.poolManager!;
    await call(pm, initialize, "initialize", [[t0, t1, 10_000, 60, steady.address], Q96]); // static fee above the hallmark
    await call(pm, initialize, "initialize", [["0x0000000000000000000000000000000000000000", t0, 3000, 60, steady.address], Q96]); // native ETH
    const pools = await sdk().listPools({ hook: steady.address });
    const by = (pred: (p: (typeof pools)[number]) => boolean) => pools.find(pred)!;
    expect(by((p) => p.fee.staticPips === 10_000)).toMatchObject({ supported: false, unsupportedReason: "static-fee-above-hallmark" });
    expect(by((p) => p.currency0.symbol === "ETH")).toMatchObject({ supported: false, unsupportedReason: "native-currency" });
  });
});

describe("getTokenState, getProtocolTotals, getClaimable", () => {
  it("reads balance and router allowance, and sees an approval built by the SDK", async () => {
    const p = sdk();
    expect(await p.getTokenState(t0, TRADER)).toEqual({ balance: 1_000_000n * E18, allowance: 0n });
    await send(p.buildApproval(t0, 5n * E18), TRADER);
    expect(await p.getTokenState(t0, TRADER)).toEqual({ balance: 1_000_000n * E18, allowance: 5n * E18 });
    await expect(p.getTokenState("0xnot" as never, TRADER)).rejects.toMatchObject({ kind: "invalid-request" });
  });

  it("reads vault totals and claimable amounts", async () => {
    const p = sdk();
    expect(await p.getProtocolTotals()).toMatchObject({ totalBondedWei: 2n * E18, totalClaimableWei: 0n, burnedWei: 0n });
    expect(await p.getClaimable(TRADER)).toBe(0n);
  });

  it("states that reviews are not available instead of returning an empty list", async () => {
    await expect(sdk().getReviews(steady.address)).rejects.toMatchObject({ kind: "deployment", reason: "not-configured" });
  });
});
