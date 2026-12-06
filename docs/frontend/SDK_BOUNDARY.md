# Console and SDK integration boundary

Status: agreed boundary, 2026-12-05 (maintainer decision FD-1); interface version 2 since M4.2. The SDK (`sdk/`, milestone M4.2) was owned by Cursor and was reassigned to Claude Code by the maintainer on 2026-12-05. The console (`console/`) is owned by Claude Code. This file is the contract between them. A change to it is made in this file first, in its own commit, and noted in both `docs/frontend/STATUS.md` and `docs/STATUS.md`.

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
   - `sdk` adapter: the real SDK, in `console/src/protocol/sdk-adapter.ts` (F7). The SDK implements the interface directly, so the adapter only chooses the deployment manifest and the RPC endpoint.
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

Version 2 (M4.2). `sdk/src/types.ts` is this block with `export` added, and `console/src/protocol/boundary.ts` is identical to it (since F7; checked by `console/tests/unit/boundary.test.ts`). Differences from version 1 are in section 5.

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
  | { kind: "unknown"; data?: Hash }
  // v2. The deployment cannot be used: wrong chain, no code at a manifest address, contracts not wired to each
  // other, required configuration missing, or an RPC without a method the SDK needs.
  | { kind: "deployment"; reason: "wrong-chain" | "missing-code" | "wiring" | "not-configured" | "unsupported-rpc"; message: string }
  // v2. The input token could not be pulled: balance too low, or the token's transferFrom failed.
  | { kind: "token"; reason: "insufficient-balance" | "transfer-failed"; token?: Address }
  // v2. The request itself is malformed (address format, unknown pool, negative amount). Nothing was sent.
  | { kind: "invalid-request"; message: string };

type SwapOutcome =
  | { kind: "executed"; amountIn: bigint; amountOut: bigint; inputRefund: bigint; measurement: Measurement }
  | { kind: "violation-recorded"; evidenceHash: Hash; reporter: Address; strikes: number; measurement: Measurement }
  | { kind: "violation-not-recorded"; evidenceHash: Hash; measurement: Measurement }
  | { kind: "failed"; error: ProtocolError };

interface SwapPreview extends Provenance {
  predicted: SwapOutcome;                                           // from simulation; never shown as final
  baselineAvailable: boolean;                                       // false when only eth_call was possible
  needsApproval?: { token: Address; amount: bigint };
  stateHash: Hash;                                                  // v2: the state the prediction depends on
}

/** v2: a receipt as the SDK needs it. viem's TransactionReceipt satisfies it. */
interface ReceiptInput {
  logs: readonly { address: Address; topics: readonly Hash[]; data: Hash; logIndex?: number | null }[];
  status: "success" | "reverted";
  blockNumber: bigint;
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
  decodeSwapReceipt(receipt: ReceiptInput, request: SwapRequest): Promise<SwapOutcome>;   // v2
  isPreviewCurrent(request: SwapRequest, preview: SwapPreview): Promise<boolean>;         // v2
  decodeError(error: unknown): ProtocolError;
}
```

## 4. Semantics the SDK must guarantee

- `measurement.bound` uses D-003 exactly: `floor` for exact input, `ceil` for exact output, with `maxExtraBps` for the swap direction.
- `violation-recorded` is returned only when the receipt has `ViolationDetected`, and `violation-not-recorded` only when it has `ViolationRecordingFailed`. Nothing else maps to a violation.
- Every router revert maps to `refused` or `non-conforming`, never to a violation.
- `listEvents` reads from `deploymentBlock`, in chunks, with no polling. Repeated calls must be served from a cache unless `fromBlock` asks for newer blocks.
- An `rpc` error with HTTP 429 is `retryable: true`.
- `listEvents` never returns a partial range. If any chunk fails, the call rejects with a retryable `rpc` error naming the blocks not read; blocks already read are kept, so a retry resumes at the failed chunk.
- An executed swap's measurement uses the hallmark in force at that swap, not at the latest block (see section 6, Q4 and receipts).
- A refused, non-conforming or unmeasured swap is never reported as a violation, and a successful preview is a prediction, not a guarantee: the transaction can still fail or measure differently if state changes first.

## 5. Change log

| Date | Change |
|---|---|
| 2026-12-05 | First version, written from `contracts/src` interfaces at `e0e7d41`. |
| 2026-12-05 | Version 2 (M4.2, written with the implementation in `sdk/`). `ProtocolError` gains `deployment` (`wrong-chain`, `missing-code`, `wiring`, `not-configured`, `unsupported-rpc`), `token` (`insufficient-balance`, `transfer-failed`) and `invalid-request`. `SwapPreview` gains `stateHash`; `AssayProtocol` gains `isPreviewCurrent(request, preview)`. `decodeSwapReceipt` becomes asynchronous and takes `(receipt with blockNumber, request)`. No field or method of version 1 was removed or renamed. Reasons in section 6. |

## 6. Questions resolved at M4.2

Each answer was derived from `contracts/src` and checked by a test against the real contracts on local Anvil (`sdk/test/integration/`, DevStack deployment).

**Q1. Spender and sender of `buildApproval`.** The spender is `AssayRouter`: `swap` pulls the input with `safeTransferFrom(msg.sender, manager, amount)`, so the sender is the trader account that will send the swap (`SwapRequest.account`). `previewSwap` asks for exactly the input amount for exact input and the input limit for exact output; nothing is left approved after an exact-input swap. Test: `swap.test.ts`, "previews, approves exactly, executes".

**Q2. The three `HookNotGuardable` reasons.** The error carries the registry's `GuardFailure` enum: 0 `NotActive`, 1 `CodeHashMismatch`, 2 `NotBonded`, mapped to `hook-not-active`, `code-hash-mismatch` and `not-bonded`. An unknown enum value decodes as `unknown`. Tests: `errors.test.ts`, and on chain in `swap.test.ts` (code replaced with `anvil_setCode`; unbonding past `UNBOND_DELAY`; a suspended hook).

**Q3. Typed failure or rejection.** `previewSwap` resolves with `predicted.kind = "failed"` for any revert of the simulated swap, including undecodable ones (`unknown`), and for an exact-input balance below the amount (`token`, `insufficient-balance`). It rejects only when it cannot simulate: RPC failure (`rpc`), deployment problems (`deployment`), malformed requests or unknown pools (`invalid-request`), and an RPC without `eth_simulateV1` (`deployment`, `unsupported-rpc`). The simulation runs approval and swap together in one `eth_simulateV1` block at the head, so a preview is available before the approval. There is no `eth_call` fallback, so `baselineAvailable` is always true when a preview resolves.

**Q4. Preview validity and stale state.** A preview describes the head block it names (`blockNumber`). `stateHash` is the keccak of the registry's `guardView` result for the hook, the pool's slot0 and liquidity words (read with `PoolManager.extsload`), and the account's input-token balance and router allowance, all at that block. `isPreviewCurrent(request, preview)` recomputes it at the current head; any difference means the preview is stale. The console keeps its 60-second ceiling as a UX limit. A current preview is still not a guarantee: state can change between the check and inclusion, and the router measures again. Tests: another account's swap, an approval and a hallmark change each make a preview stale.

**F5 gaps.**
- *No deployment on the selected network.* Every method first validates the deployment once: chain id, code at each address (and code hashes when the manifest gives them), and the wiring between the contracts (`router.manager`/`registry`, `registry.router`/`vault`/`resolver`/`initialized`, `vault.registry`). Failure rejects with `{ kind: "deployment", reason }`. The SDK makes no requests for a network it has no manifest for. Tests: `network.test.ts`.
- *Incomplete event ranges.* See section 4: all or nothing, with resumable retries. Test: `events.test.ts` fails one chunk on purpose.
- *Listing reviews efficiently.* Not implemented. `getReviews` rejects with `deployment`, `not-configured`. Reviewer discovery needs the ENSv2 review resolver's events, and DevStack stubs ENS, so no design can be tested locally yet. Proposal, not agreed: a `listReviews({ hooks? })` that scans the review resolver's record-change events once from `deploymentBlock`, as `listEvents` does, and groups them by hook. This is an open item for M4.4 or later.

**Receipts.** An executed swap's measurement needs the hallmark in force at the swap, which `GuardedSwapExecuted` does not carry. `decodeSwapReceipt` reads the hook's record at the previous block, replays the registry's `HallmarkActivated` and `HallmarkQueued` events in the receipt's block before the swap's log, then applies the lazy activation rule (a queued loosening is in force from its ETA, with no event) at that block's timestamp. A reverted receipt carries no revert data, so it decodes as `failed` with `unknown`; the reason is available from `decodeError` on the wallet's estimate or a replayed call. Tests: tightening in the same block, loosening at its ETA, reverted transaction.

**Margin.** `marginBps` is rounded conservatively: headroom inside the bound is rounded down, a breach past it is rounded up and is at least 1, so its sign always agrees with the outcome. The DevStack `bait` swap is -45.

**Limits of version 2.**
- `listPools` lists only pools initialized from `deploymentBlock` onward whose hook is registered; pools whose token decimals cannot be read are omitted.
- `ens` is false on every network: ENSv2 name resolution is not implemented.
- `getOperatorState` and the operator builders are not implemented.
- The Sepolia manifest written by `Deploy.s.sol` has no deployment block; `parseManifest` requires one to be given (M4.4).
