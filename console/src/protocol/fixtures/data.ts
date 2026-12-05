// Development fixtures (SDK_BOUNDARY.md section 1, rule 3). Not protocol state: nothing here was read from a chain.
// Addresses are synthetic (zeros in the middle) and never collide with a real deployment; the low 14 bits of each
// hook address match its listed permissions, as on a real chain. Measurements follow D-003 exactly; this is checked
// by tests/unit/fixtures.test.ts, so the console itself never computes a bound.
import type {
  Address,
  Hallmark,
  Hash,
  HookDetail,
  NetworkInfo,
  PoolInfo,
  ProtocolEvent,
  Review,
  TokenInfo,
} from "../boundary";

// Fixtures are never read from a chain. The id is local Anvil's (31337) because fixture mode's wallet layer runs
// against a local Anvil chain, the only chain fixture mode accepts (F6). No Assay contract is called there.
export const FIXTURE_CHAIN_ID = 31_337;
const src = { source: "fixture" as const, chainId: FIXTURE_CHAIN_ID };
const ETH = 10n ** 18n;

const contract = (n: number): Address => `0x${n.toString(16).padStart(40, "0")}`;
const hookAddress = (n: number, flags: number): Address =>
  `0x${n.toString(16).padStart(4, "0")}${"0".repeat(32)}${flags.toString(16).padStart(4, "0")}`;
const hash = (seed: string): Hash => `0x${seed.repeat(64).slice(0, 64)}`;

/** Unix time of the fixture snapshot. Fixed, so screens and tests never depend on the clock. Fixture events carry
 * no timestamps (the field is optional in the boundary); hook times below are relative to this value. */
export const T0 = 1_796_000_000n;
const DAY = 86_400n;
export const SNAPSHOT_BLOCK = 3_120n;

export const network: NetworkInfo = {
  ...src,
  blockNumber: SNAPSHOT_BLOCK,
  name: "Development fixtures",
  kind: "local-isolated",
  ens: false,
  contracts: {
    router: contract(0xa0001),
    registry: contract(0xa0002),
    vault: contract(0xa0003),
    resolver: contract(0xa0004),
    reviewResolver: contract(0xa0005),
  },
  deploymentBlock: 1n,
};

export const tokens: Record<"FXA" | "FXB" | "FXU" | "ETH", TokenInfo> = {
  FXA: { address: contract(0xb0001), symbol: "FXA", decimals: 18 },
  FXB: { address: contract(0xb0002), symbol: "FXB", decimals: 18 },
  FXU: { address: contract(0xb0003), symbol: "FXU", decimals: 6 },
  ETH: { address: contract(0), symbol: "ETH", decimals: 18 },
};

const operators = { a: contract(0xc0001), b: contract(0xc0002), c: contract(0xc0003) };
const reporters = { r: contract(0xd0001), s: contract(0xd0002) };

const hm = (version: number, maxLpFeePips: number, a: number, b: number): Hallmark => ({
  version,
  maxLpFeePips,
  maxExtraBps0to1: a,
  maxExtraBps1to0: b,
});

const F = { beforeInitialize: 0x2000, beforeSwap: 0x80, afterSwap: 0x40, afterSwapReturnDelta: 0x4 };
const flagsOf = (...names: (keyof typeof F)[]) => ({ bits: names.reduce((s, n) => s | F[n], 0), names });

type HookSeed = Omit<HookDetail, "source" | "chainId" | "blockNumber" | "hook" | "permissions"> & {
  n: number;
  flags: ReturnType<typeof flagsOf>;
};

function hook(seed: HookSeed): HookDetail {
  const { n, flags, ...rest } = seed;
  return {
    ...src,
    blockNumber: SNAPSHOT_BLOCK,
    hook: hookAddress(n, flags.bits),
    permissions: { flags: flags.names, rejected: [] },
    ...rest,
  };
}

export const hooks: HookDetail[] = [
  hook({
    n: 1,
    flags: flagsOf("beforeInitialize", "afterSwap", "afterSwapReturnDelta"),
    label: "flat-fee",
    operator: operators.a,
    status: "active",
    strikes: 0,
    guardable: true,
    activeHallmark: hm(1, 3000, 30, 30),
    bondWei: 1n * ETH,
    codeHash: hash("5e1d"),
    codeMatches: true,
    bond: { amountWei: 1n * ETH },
  }),
  hook({
    n: 2,
    flags: flagsOf("beforeInitialize", "beforeSwap", "afterSwap", "afterSwapReturnDelta"),
    label: "dynamic-fee",
    operator: operators.a,
    status: "active",
    strikes: 0,
    guardable: true,
    activeHallmark: hm(2, 5000, 25, 40),
    pendingLoosening: { hallmark: hm(3, 5000, 40, 40), eta: T0 + 2n * DAY },
    bondWei: 2n * ETH,
    codeHash: hash("d7a2"),
    codeMatches: true,
    recordsResolver: contract(0xe0001),
    bond: { amountWei: 2n * ETH },
  }),
  hook({
    n: 3,
    flags: flagsOf("afterSwap", "afterSwapReturnDelta"),
    label: "winding-down",
    operator: operators.b,
    status: "active",
    strikes: 0,
    guardable: true,
    activeHallmark: hm(1, 500, 20, 20),
    bondWei: ETH / 2n,
    codeHash: hash("91c0"),
    codeMatches: true,
    bond: { amountWei: ETH / 2n, unbondingAt: T0 - DAY, withdrawableAt: T0 + 2n * DAY },
  }),
  hook({
    n: 4,
    flags: flagsOf("beforeInitialize", "afterSwap"),
    label: "awaiting-bond",
    operator: operators.c,
    status: "registered",
    strikes: 0,
    guardable: false,
    bondWei: 0n,
    codeHash: hash("4b0e"),
    codeMatches: true,
    bond: { amountWei: 0n },
  }),
  hook({
    n: 5,
    flags: flagsOf("afterSwap", "afterSwapReturnDelta"),
    label: "over-take",
    operator: operators.b,
    status: "suspended",
    strikes: 1,
    guardable: false,
    bondWei: 0n,
    codeHash: hash("0f7a"),
    codeMatches: true,
    bond: { amountWei: 1n * ETH, frozenAt: T0 - 3_600n, settleableAt: T0 - 3_600n + DAY, reporter: reporters.r },
    suspendedAt: T0 - 3_600n,
    reinstateAt: T0 - 3_600n + 2n * DAY,
  }),
  hook({
    n: 6,
    flags: flagsOf("beforeInitialize", "afterSwap", "afterSwapReturnDelta"),
    label: "code-changed",
    operator: operators.c,
    status: "active",
    strikes: 0,
    guardable: false,
    activeHallmark: hm(1, 3000, 30, 30),
    bondWei: 1n * ETH,
    codeHash: hash("c0de"),
    codeMatches: false,
    bond: { amountWei: 1n * ETH },
  }),
  hook({
    n: 7,
    flags: flagsOf("afterSwap", "afterSwapReturnDelta"),
    label: "retired-example",
    operator: operators.a,
    status: "revoked",
    strikes: 0,
    guardable: false,
    bondWei: 0n,
    codeHash: hash("7e71"),
    codeMatches: true,
    bond: { amountWei: 0n },
    revocation: "retired",
  }),
  hook({
    n: 8,
    flags: flagsOf("beforeSwap", "afterSwap", "afterSwapReturnDelta"),
    label: "three-strikes",
    operator: operators.c,
    status: "revoked",
    strikes: 3,
    guardable: false,
    bondWei: 0n,
    codeHash: hash("3a3a"),
    codeMatches: true,
    bond: { amountWei: 0n },
    revocation: "violations",
  }),
];

const H = Object.fromEntries(hooks.map((h) => [h.label, h.hook])) as Record<string, Address>;

let poolSeed = 0;
function pool(hookLabel: string, c0: TokenInfo, c1: TokenInfo, fee: PoolInfo["fee"], rest: Partial<PoolInfo> = {}): PoolInfo {
  poolSeed += 1;
  const h = hooks.find((x) => x.label === hookLabel)!;
  return {
    ...src,
    blockNumber: SNAPSHOT_BLOCK,
    poolId: hash(`${poolSeed.toString(16)}e`),
    hook: h.hook,
    currency0: c0,
    currency1: c1,
    fee,
    tickSpacing: 60,
    supported: h.guardable,
    unsupportedReason: h.guardable ? undefined : "hook-not-guardable",
    ...rest,
  };
}

export const pools: PoolInfo[] = [
  pool("flat-fee", tokens.FXA, tokens.FXB, { dynamic: false, staticPips: 3000 }),
  pool("flat-fee", tokens.FXA, tokens.FXB, { dynamic: false, staticPips: 10000 }, {
    tickSpacing: 200,
    supported: false,
    unsupportedReason: "static-fee-above-hallmark",
  }),
  pool("flat-fee", tokens.ETH, tokens.FXB, { dynamic: false, staticPips: 3000 }, {
    supported: false,
    unsupportedReason: "native-currency",
  }),
  pool("dynamic-fee", tokens.FXA, tokens.FXU, { dynamic: true }),
  pool("winding-down", tokens.FXB, tokens.FXU, { dynamic: false, staticPips: 500 }, { tickSpacing: 10 }),
  pool("awaiting-bond", tokens.FXA, tokens.FXB, { dynamic: false, staticPips: 3000 }),
  pool("over-take", tokens.FXA, tokens.FXB, { dynamic: false, staticPips: 3000 }),
  pool("code-changed", tokens.FXA, tokens.FXB, { dynamic: false, staticPips: 3000 }),
];

let txSeed = 0;
type EventBody = ProtocolEvent extends infer E ? (E extends ProtocolEvent ? Omit<E, keyof typeof src | "blockNumber" | "txHash" | "logIndex" | "timestamp" | "hook"> : never) : never;
function ev(block: number, hookLabel: string | null, body: EventBody, logIndex = 0): ProtocolEvent {
  txSeed += 1;
  return {
    ...src,
    blockNumber: BigInt(block),
    txHash: hash(`${txSeed.toString(16).padStart(3, "0")}f`),
    logIndex,
    ...(hookLabel ? { hook: H[hookLabel] } : {}),
    ...body,
  } as ProtocolEvent;
}

const reg = (label: string, operator: Address): EventBody => ({ type: "hook-registered", label, operator });
const swap = (trader: Address, amountIn: bigint, amountOut: bigint, baseline: bigint): EventBody => ({
  type: "guarded-swap",
  trader,
  amountIn,
  amountOut,
  inputRefund: 0n,
  baseline,
});
const traders = { t: contract(0xf0001), u: contract(0xf0002) };

/** Oldest first; the adapter returns newest first, as a log reader would after sorting. */
const history: ProtocolEvent[] = [
  ev(12, "three-strikes", reg("three-strikes", operators.c)),
  ev(14, "three-strikes", { type: "hallmark-activated", hallmark: hm(1, 3000, 20, 20) }, 1),
  ev(20, "three-strikes", { type: "bonded", amountWei: ETH / 4n, totalWei: ETH / 4n }),
  ev(22, "three-strikes", { type: "hook-activated" }),
  ev(40, "flat-fee", reg("flat-fee", operators.a)),
  ev(40, "flat-fee", { type: "hallmark-activated", hallmark: hm(1, 3000, 30, 30) }, 1),
  ev(44, "flat-fee", { type: "bonded", amountWei: 1n * ETH, totalWei: 1n * ETH }),
  ev(45, "flat-fee", { type: "hook-activated" }),
  ev(61, "three-strikes", {
    type: "violation",
    reporter: reporters.r,
    evidenceHash: hash("e1"),
    strikes: 1,
    measurement: { baseline: 812004417765112950n, bound: 810380408929582724n, actual: 807538393467404828n, maxExtraBps: 20, hallmarkVersion: 1, marginBps: -35 },
  }),
  ev(61, "three-strikes", { type: "frozen", reporter: reporters.r, amountWei: ETH / 4n }, 1),
  ev(200, "three-strikes", { type: "settled", reporter: reporters.r, bountyWei: ETH / 20n, burnedWei: ETH / 5n }),
  ev(210, "three-strikes", { type: "hook-reinstated" }),
  ev(212, "three-strikes", { type: "bonded", amountWei: ETH / 4n, totalWei: ETH / 4n }),
  ev(213, "three-strikes", { type: "hook-activated" }),
  ev(300, "dynamic-fee", reg("dynamic-fee", operators.a)),
  ev(300, "dynamic-fee", { type: "hallmark-activated", hallmark: hm(1, 5000, 30, 40) }, 1),
  ev(305, "dynamic-fee", { type: "bonded", amountWei: 2n * ETH, totalWei: 2n * ETH }),
  ev(306, "dynamic-fee", { type: "hook-activated" }),
  ev(320, "flat-fee", swap(traders.t, 1n * ETH, 995506739890164751n, 996503243133298050n)),
  ev(402, "three-strikes", {
    type: "violation",
    reporter: reporters.s,
    evidenceHash: hash("e2"),
    strikes: 2,
    measurement: { baseline: 1203318874001200004n, bound: 1200912236253197603n, actual: 1197542943405994243n, maxExtraBps: 20, hallmarkVersion: 1, marginBps: -27 },
  }),
  ev(402, "three-strikes", { type: "frozen", reporter: reporters.s, amountWei: ETH / 4n }, 1),
  ev(520, "three-strikes", { type: "settled", reporter: reporters.s, bountyWei: ETH / 20n, burnedWei: ETH / 5n }),
  ev(530, "three-strikes", { type: "hook-reinstated" }),
  ev(531, "three-strikes", { type: "bonded", amountWei: ETH / 4n, totalWei: ETH / 4n }),
  ev(532, "three-strikes", { type: "hook-activated" }),
  ev(700, "winding-down", reg("winding-down", operators.b)),
  ev(700, "winding-down", { type: "hallmark-activated", hallmark: hm(1, 500, 20, 20) }, 1),
  ev(702, "winding-down", { type: "bonded", amountWei: ETH / 2n, totalWei: ETH / 2n }),
  ev(703, "winding-down", { type: "hook-activated" }),
  ev(880, "dynamic-fee", swap(traders.u, 5n * ETH, 4976128610501550811n, 4987100231009772311n)),
  ev(901, "three-strikes", {
    type: "violation",
    reporter: reporters.r,
    evidenceHash: hash("e3"),
    strikes: 3,
    measurement: { baseline: 501250000n, bound: 502252500n, actual: 505761250n, maxExtraBps: 20, hallmarkVersion: 1, marginBps: -70 },
  }),
  ev(901, "three-strikes", { type: "frozen", reporter: reporters.r, amountWei: ETH / 4n }, 1),
  ev(901, "three-strikes", { type: "hook-revoked" }, 2),
  ev(1010, "three-strikes", { type: "settled", reporter: reporters.r, bountyWei: ETH / 20n, burnedWei: ETH / 5n }),
  ev(1100, null, { type: "claimed", account: reporters.s, to: reporters.s, amountWei: ETH / 20n }),
  ev(1400, "retired-example", reg("retired-example", operators.a)),
  ev(1400, "retired-example", { type: "hallmark-activated", hallmark: hm(1, 3000, 10, 10) }, 1),
  ev(1520, "retired-example", { type: "hook-retired" }),
  ev(1520, "retired-example", { type: "hook-revoked" }, 1),
  ev(1800, "code-changed", reg("code-changed", operators.c)),
  ev(1800, "code-changed", { type: "hallmark-activated", hallmark: hm(1, 3000, 30, 30) }, 1),
  ev(1803, "code-changed", { type: "bonded", amountWei: 1n * ETH, totalWei: 1n * ETH }),
  ev(1804, "code-changed", { type: "hook-activated" }),
  ev(2200, "over-take", reg("over-take", operators.b)),
  ev(2200, "over-take", { type: "hallmark-activated", hallmark: hm(1, 3000, 30, 30) }, 1),
  ev(2204, "over-take", { type: "bonded", amountWei: 1n * ETH, totalWei: 1n * ETH }),
  ev(2205, "over-take", { type: "hook-activated" }),
  ev(2600, "flat-fee", swap(traders.u, 3n * ETH / 2n, 1499474001813065000n, 1500224113870000000n)),
  ev(2900, "awaiting-bond", reg("awaiting-bond", operators.c)),
  ev(2900, "awaiting-bond", { type: "hallmark-activated", hallmark: hm(1, 3000, 15, 15) }, 1),
  ev(2950, "dynamic-fee", { type: "hallmark-activated", hallmark: hm(2, 5000, 25, 40) }),
  ev(2990, "winding-down", { type: "unbond-started" }),
  ev(3000, "dynamic-fee", { type: "hallmark-queued", hallmark: hm(3, 5000, 40, 40), eta: T0 + 2n * DAY }),
  ev(3050, "dynamic-fee", swap(traders.t, 5n * ETH / 2n, 2486954252349112718n, 2493187220400113001n)),
  ev(3110, "over-take", {
    type: "violation",
    reporter: reporters.r,
    evidenceHash: hash("e4"),
    strikes: 1,
    measurement: { baseline: 1994211408115730002n, bound: 1988228773891382811n, actual: 1980251928258919891n, maxExtraBps: 30, hallmarkVersion: 1, marginBps: -39 },
  }),
  ev(3110, "over-take", { type: "frozen", reporter: reporters.r, amountWei: 1n * ETH }, 1),
];

export const events: ProtocolEvent[] = [...history].reverse();

// Vault totals consistent with the events above: bonds held (including frozen and unbonding), bounties credited
// but not claimed (three of 0.05 ETH, one claimed), and the burned share of three settlements.
export const totals = {
  ...src,
  blockNumber: SNAPSHOT_BLOCK,
  totalBondedWei: hooks.reduce((s, h) => s + h.bond.amountWei, 0n),
  totalClaimableWei: ETH / 10n,
  burnedWei: (ETH * 3n) / 5n,
};

export const reviews: Review[] = [
  {
    ...src,
    blockNumber: SNAPSHOT_BLOCK,
    reviewerId: "example-reviewer",
    hook: H["flat-fee"]!,
    text: `Example review text. Read the afterSwap fee path at code hash ${hash("5e1d")} against hallmark v1.`,
  },
  {
    ...src,
    blockNumber: SNAPSHOT_BLOCK,
    reviewerId: "second-example",
    hook: H["dynamic-fee"]!,
    text: "Example review text. The dynamic fee is capped in code at the hallmark's maximum LP fee.",
  },
];
