// The console's only view of the protocol. Types only; no logic.
// Mirrors docs/frontend/SDK_BOUNDARY.md section 3 exactly (maintainer decision FD-1): change that document
// first, then this file. Implementations: the SDK adapter (M4.2, Cursor) or the labeled fixture adapter.

export type Address = `0x${string}`;
export type Hash = `0x${string}`;
export type Source = "chain" | "fixture";

export interface Provenance { source: Source; chainId: number; blockNumber: bigint }

export interface NetworkInfo extends Provenance {
  name: string;                         // "Anvil (isolated)", "Anvil (Sepolia fork)", "Sepolia"
  kind: "local-isolated" | "local-fork" | "public";
  ens: boolean;                         // ENSv2 records and canonicalHook available
  explorerUrl?: string;                 // only for networks with a verified explorer
  contracts: { router: Address; registry: Address; vault: Address; resolver?: Address; reviewResolver?: Address };
  parentName?: string;                  // e.g. "assay.eth" once registered
  deploymentBlock: bigint;
}

export interface Hallmark { version: number; maxLpFeePips: number; maxExtraBps0to1: number; maxExtraBps1to0: number }

export type HookStatus = "registered" | "active" | "suspended" | "revoked";

export interface HookPermissions { flags: string[]; rejected: string[] }   // names of v4 permission bits; rejected per D-023

export interface HookSummary extends Provenance {
  hook: Address; label: string; name?: string;                      // name only when ENS resolution was performed
  operator: Address; status: HookStatus; strikes: number;
  guardable: boolean;                                               // guardView: Active, code hash matches, bonded
  activeHallmark?: Hallmark;                                        // absent unless Active (I-12)
  pendingLoosening?: { hallmark: Hallmark; eta: bigint };
  bondWei: bigint;                                                  // bond that counts (isBonded), else 0n
}

export interface HookDetail extends HookSummary {
  codeHash: Hash; codeMatches: boolean; recordsResolver?: Address;
  permissions: HookPermissions;
  bond: { amountWei: bigint; unbondingAt?: bigint; withdrawableAt?: bigint; frozenAt?: bigint; settleableAt?: bigint; reporter?: Address };
  suspendedAt?: bigint; reinstateAt?: bigint;
  revocation?: "retired" | "violations";
  canonical?: { checked: boolean; ok: boolean };                    // absent when the network has no ENS
}

export interface TokenInfo { address: Address; symbol: string; decimals: number }

export interface PoolInfo extends Provenance {
  poolId: Hash; hook: Address; currency0: TokenInfo; currency1: TokenInfo;
  fee: { dynamic: boolean; staticPips?: number }; tickSpacing: number;
  supported: boolean; unsupportedReason?: "native-currency" | "static-fee-above-hallmark" | "hook-not-guardable";
}

export interface SwapRequest {
  poolId: Hash; zeroForOne: boolean;
  mode: "exact-input" | "exact-output"; amount: bigint;             // positive; the SDK applies the sign convention
  limit: bigint;                                                    // min out (exact input) or max in (exact output)
  recipient: Address; reporter?: Address; deadline: bigint;
  sqrtPriceLimitX96?: bigint; hookData?: Hash; account: Address;
}

export interface Measurement {
  baseline: bigint; bound: bigint; actual: bigint;                  // unspecified side, token base units
  maxExtraBps: number; hallmarkVersion: number; marginBps: number;  // marginBps < 0 means past the bound
}

export type NonConformity = "baseline-partial-fill" | "swap-failed" | "actual-partial-fill" | "unexpected-failure" | "pool-fee-above-hallmark";
export type Refusal = "hook-not-active" | "code-hash-mismatch" | "not-bonded" | "deadline-expired" | "zero-amount"
             | "unsupported-currency" | "invalid-recipient" | "limit-not-met" | "meter-cap" | "meter-price-limit" | "meter-invalid-fee"
             | "pool-not-initialized";
// CurveMeter errors map as: StepLimitExceeded, CrossingLimitExceeded -> meter-cap; PriceLimitAlreadyExceeded,
// PriceLimitOutOfBounds -> meter-price-limit; InvalidLpFee, InvalidFeeForExactOut -> meter-invalid-fee;
// PoolNotInitialized -> pool-not-initialized; AmountSpecifiedZero -> zero-amount.

export type ProtocolError =
  | { kind: "refused"; reason: Refusal; detail?: Record<string, bigint | number | string> }
  | { kind: "non-conforming"; reason: NonConformity }
  | { kind: "registry" | "vault"; name: string; detail?: Record<string, bigint | number | string> }
  | { kind: "wallet"; message: string } | { kind: "rpc"; message: string; retryable: boolean }
  | { kind: "unknown"; data?: Hash };

export type SwapOutcome =
  | { kind: "executed"; amountIn: bigint; amountOut: bigint; inputRefund: bigint; measurement: Measurement }
  | { kind: "violation-recorded"; evidenceHash: Hash; reporter: Address; strikes: number; measurement: Measurement }
  | { kind: "violation-not-recorded"; evidenceHash: Hash; measurement: Measurement }
  | { kind: "failed"; error: ProtocolError };

export interface SwapPreview extends Provenance {
  predicted: SwapOutcome;                                           // from simulation; never shown as final
  baselineAvailable: boolean;                                       // false when only eth_call was possible
  needsApproval?: { token: Address; amount: bigint };
}

export interface TxRequest { to: Address; data: Hash; value: bigint }

export type ProtocolEvent = Provenance & { txHash: Hash; logIndex: number; timestamp?: bigint; hook?: Address } & (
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

export interface Review extends Provenance { reviewerId: string; hook: Address; text: string }

export interface AssayProtocol {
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
