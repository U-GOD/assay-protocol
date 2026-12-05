# Console and SDK integration boundary

Status: agreed boundary, 2026-12-05 (maintainer decision FD-1). The SDK (`sdk/`, milestone M4.2) is owned by Cursor. The console (`console/`) is owned by Claude Code. This file is the contract between them. A change to it is made in this file first, in its own commit, and noted in both `docs/frontend/STATUS.md` and `docs/STATUS.md`.

## 1. Rules

1. **The console contains no protocol logic.** It does not:
   - encode or decode contract calls;
   - compute the D-003 bound;
   - decode hook permission bits;
   - interpret revert data;
   - read logs.

   All of that is the SDK's.
2. **The console depends only on the TypeScript interface in `console/src/protocol/boundary.ts`.** That file mirrors section 3 of this document and contains types only.
3. **Two implementations of the interface may exist:**
   - `sdk` adapter: a thin mapping from the real SDK to the interface. Written by whoever integrates M4.2, in `console/src/protocol/sdk-adapter.ts`.
   - `fixture` adapter: development data for isolated UI work, in `console/src/protocol/fixtures/`.

   It is enabled only when `NEXT_PUBLIC_ASSAY_DATA=fixture`. Every object it returns carries `source: "fixture"`, and the console shows a persistent banner "Development fixture data. Not protocol state." whenever it is active. Fixture values are internally consistent (the bound follows D-003), but they are never presented as chain data.
4. **When neither adapter is available**, the application shows "Protocol data is not available in this build" and makes no requests.
5. **The console sends transactions itself** with wagmi, using request objects the SDK builds. The SDK never holds a wallet.
6. **Amounts are `bigint`** in token base units. Formatting is the console's job; arithmetic on protocol values is the SDK's.

## 2. What the console needs from the SDK, by screen

| Screen | Calls |
|---|---|
| Overview | `getNetwork`, `listHooks`, `getProtocolTotals`, `listEvents({ limit })`, `getClaimable(account)` |
| Hooks list | `listHooks` |
| Hook detail | `getHook`, `listEvents({ hook })`, `listPools({ hook })`, `getReviews(hook)`, `buildSettle` |
| Guarded swap | `listPools`, `getHook`, `getTokenState`, `previewSwap`, `buildApproval`, `buildSwap`, `decodeSwapReceipt`, `decodeError` |
| Activity | `listEvents` |
| Reviews | `getReviews` |
| Operator (later) | `getOperatorState`, builders for `register`, `bond`, `activate`, `proposeHallmark`, `beginUnbond`, `cancelUnbond`, `withdraw`, `reinstate`, `retire`, `claim`, `claimTo` |

## 3. Interface

```ts
type Address = `0x${string}`;
type Hash = `0x${string}`;
type Source = "chain" | "fixture";

interface Provenance { source: Source; chainId: number; blockNumber: bigint }

interface NetworkInfo extends Provenance {
  name: string;                         // "Anvil (isolated)", "Anvil (Sepolia fork)", "Sepolia"
  kind: "local-isolated" | "local-fork" | "public";
  ens: boolean;                         // ENSv2 records and canonicalHook available
  explorerUrl?: string;                 // only for networks with a verified explorer
  contracts: { router: Address; registry: Address; vault: Address; resolver?: Address; reviewResolver?: Address };
  parentName?: string;                  // e.g. "assay.eth" once registered
  deploymentBlock: bigint;
}

interface Hallmark { version: number; maxLpFeePips: number; maxExtraBps0to1: number; maxExtraBps1to0: number }

type HookStatus = "registered" | "active" | "suspended" | "revoked";

interface HookPermissions { flags: string[]; rejected: string[] }   // names of v4 permission bits; rejected per D-023

interface HookSummary extends Provenance {
  hook: Address; label: string; name?: string;                      // name only when ENS resolution was performed
  operator: Address; status: HookStatus; strikes: number;
  guardable: boolean;                                               // guardView: Active, code hash matches, bonded
  activeHallmark?: Hallmark;                                        // absent unless Active (I-12)
  pendingLoosening?: { hallmark: Hallmark; eta: bigint };
  bondWei: bigint;                                                  // bond that counts (isBonded), else 0n
}

interface HookDetail extends HookSummary {
  codeHash: Hash; codeMatches: boolean; recordsResolver?: Address;
  permissions: HookPermissions;
  bond: { amountWei: bigint; unbondingAt?: bigint; withdrawableAt?: bigint; frozenAt?: bigint; settleableAt?: bigint; reporter?: Address };
  suspendedAt?: bigint; reinstateAt?: bigint;
  revocation?: "retired" | "violations";
  canonical?: { checked: boolean; ok: boolean };                    // absent when the network has no ENS
}

interface TokenInfo { address: Address; symbol: string; decimals: number }

interface PoolInfo extends Provenance {
  poolId: Hash; hook: Address; currency0: TokenInfo; currency1: TokenInfo;
  fee: { dynamic: boolean; staticPips?: number }; tickSpacing: number;
  supported: boolean; unsupportedReason?: "native-currency" | "static-fee-above-hallmark" | "hook-not-guardable";
}

interface SwapRequest {
  poolId: Hash; zeroForOne: boolean;
  mode: "exact-input" | "exact-output"; amount: bigint;             // positive; the SDK applies the sign convention
  limit: bigint;                                                    // min out (exact input) or max in (exact output)
  recipient: Address; reporter?: Address; deadline: bigint;
  sqrtPriceLimitX96?: bigint; hookData?: Hash; account: Address;
}

interface Measurement {
  baseline: bigint; bound: bigint; actual: bigint;                  // unspecified side, token base units
  maxExtraBps: number; hallmarkVersion: number; marginBps: number;  // marginBps < 0 means past the bound
}

type NonConformity = "baseline-partial-fill" | "swap-failed" | "actual-partial-fill" | "unexpected-failure" | "pool-fee-above-hallmark";
type Refusal = "hook-not-active" | "code-hash-mismatch" | "not-bonded" | "deadline-expired" | "zero-amount"
             | "unsupported-currency" | "invalid-recipient" | "limit-not-met" | "meter-cap" | "meter-price-limit" | "meter-invalid-fee"
             | "pool-not-initialized";
// CurveMeter errors map as: StepLimitExceeded, CrossingLimitExceeded -> meter-cap; PriceLimitAlreadyExceeded,
// PriceLimitOutOfBounds -> meter-price-limit; InvalidLpFee, InvalidFeeForExactOut -> meter-invalid-fee;
// PoolNotInitialized -> pool-not-initialized; AmountSpecifiedZero -> zero-amount.

type ProtocolError =
  | { kind: "refused"; reason: Refusal; detail?: Record<string, bigint | number | string> }
  | { kind: "non-conforming"; reason: NonConformity }
  | { kind: "registry" | "vault"; name: string; detail?: Record<string, bigint | number | string> }
  | { kind: "wallet"; message: string } | { kind: "rpc"; message: string; retryable: boolean }
  | { kind: "unknown"; data?: Hash };

type SwapOutcome =
  | { kind: "executed"; amountIn: bigint; amountOut: bigint; inputRefund: bigint; measurement: Measurement }
  | { kind: "violation-recorded"; evidenceHash: Hash; reporter: Address; strikes: number; measurement: Measurement }
  | { kind: "violation-not-recorded"; evidenceHash: Hash; measurement: Measurement }
  | { kind: "failed"; error: ProtocolError };

interface SwapPreview extends Provenance {
  predicted: SwapOutcome;                                           // from simulation; never shown as final
  baselineAvailable: boolean;                                       // false when only eth_call was possible
  needsApproval?: { token: Address; amount: bigint };
}

interface TxRequest { to: Address; data: Hash; value: bigint }

type ProtocolEvent = Provenance & { txHash: Hash; logIndex: number; timestamp?: bigint; hook?: Address } & (
  | { type: "hook-registered"; label: string; operator: Address }
  | { type: "hook-activated" } | { type: "hallmark-activated"; hallmark: Hallmark }
  | { type: "hallmark-queued"; hallmark: Hallmark; eta: bigint }
  | { type: "guarded-swap"; trader: Address; amountIn: bigint; amountOut: bigint; inputRefund: bigint; baseline: bigint }
  | { type: "violation"; reporter: Address; evidenceHash: Hash; measurement: Measurement; strikes?: number }
  | { type: "violation-recording-failed"; evidenceHash: Hash }
  | { type: "hook-reinstated" } | { type: "hook-retired" } | { type: "hook-revoked" }
  | { type: "bonded"; amountWei: bigint; totalWei: bigint } | { type: "unbond-started" } | { type: "unbond-cancelled" }
  | { type: "withdrawn"; amountWei: bigint } | { type: "frozen"; reporter: Address; amountWei: bigint }
  | { type: "settled"; reporter: Address; bountyWei: bigint; burnedWei: bigint }
  | { type: "claimed"; account: Address; to: Address; amountWei: bigint }
);

interface Review extends Provenance { reviewerId: string; hook: Address; text: string }

interface AssayProtocol {
  getNetwork(): Promise<NetworkInfo>;
  listHooks(): Promise<HookSummary[]>;
  getHook(hook: Address): Promise<HookDetail | null>;
  listPools(filter?: { hook?: Address }): Promise<PoolInfo[]>;
  listEvents(filter?: { hook?: Address; types?: ProtocolEvent["type"][]; fromBlock?: bigint; limit?: number }): Promise<ProtocolEvent[]>;
  getProtocolTotals(): Promise<Provenance & { totalBondedWei: bigint; totalClaimableWei: bigint; burnedWei: bigint }>;
  getClaimable(account: Address): Promise<bigint>;
  getReviews(hook: Address): Promise<Review[]>;
  getTokenState(token: Address, account: Address): Promise<{ balance: bigint; allowance: bigint }>;
  previewSwap(request: SwapRequest): Promise<SwapPreview>;
  buildApproval(token: Address, amount: bigint): TxRequest;
  buildSwap(request: SwapRequest): TxRequest;
  buildSettle(hook: Address): TxRequest;
  decodeSwapReceipt(receipt: { logs: readonly { address: Address; topics: readonly Hash[]; data: Hash }[]; status: "success" | "reverted" }): SwapOutcome;
  decodeError(error: unknown): ProtocolError;
}
```

## 4. Semantics the SDK must guarantee

- `measurement.bound` uses D-003 exactly: `floor` for exact input, `ceil` for exact output, with `maxExtraBps` for the swap direction.
- `violation-recorded` is returned only when the receipt has `ViolationDetected`, and `violation-not-recorded` only when it has `ViolationRecordingFailed`. Nothing else maps to a violation.
- Every router revert maps to `refused` or `non-conforming`, never to a violation.
- `listEvents` reads from `deploymentBlock`, in chunks, with no polling. Repeated calls must be served from a cache unless `fromBlock` asks for newer blocks.
- An `rpc` error with HTTP 429 is `retryable: true`.

## 5. Change log

| Date | Change |
|---|---|
| 2026-12-05 | First version, written from `contracts/src` interfaces at `e0e7d41`. |
