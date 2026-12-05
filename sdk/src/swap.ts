// Guarded swap requests and outcomes. Encoding follows IAssayRouter.GuardedSwap; outcomes are read only from the
// router's and registry's own events (SDK_BOUNDARY.md section 4): `violation-recorded` needs ViolationDetected and
// the registry's ViolationRecorded for the same evidence hash; `violation-not-recorded` needs
// ViolationRecordingFailed. Nothing else is a violation.
import { encodeFunctionData, getAddress, isAddress, isHex, zeroAddress } from "viem";
import { erc20Abi, routerAbi } from "./abi.js";
import { decodeProtocolLog, type Evidence, evidenceMeasurement } from "./events.js";
import { measurementOf, withinBound } from "./measurement.js";
import type { Address, Hallmark, Hash, ProtocolError, SwapOutcome, SwapRequest, TxRequest } from "./types.js";

/** TickMath.MIN_SQRT_PRICE and MAX_SQRT_PRICE (v4-core, pinned commit). */
export const MIN_SQRT_PRICE = 4295128739n;
export const MAX_SQRT_PRICE = 1461446703485210103287273052203988822378723970342n;
const MAX_UINT256 = (1n << 256n) - 1n;
const MAX_INT256 = (1n << 255n) - 1n;

export class AssayError extends Error {
  readonly protocolError: ProtocolError;
  constructor(pe: ProtocolError) {
    super("message" in pe ? pe.message : `Assay ${pe.kind} error${"reason" in pe ? `: ${pe.reason}` : ""}`);
    this.name = "AssayError";
    this.protocolError = pe;
    Object.assign(this, pe);
  }
}

export const invalid = (message: string) => new AssayError({ kind: "invalid-request", message });

export function checkAddress(value: unknown, field: string): Address {
  if (typeof value !== "string" || !isAddress(value, { strict: false })) throw invalid(`${field} is not an address.`);
  return getAddress(value);
}

export interface PoolKey {
  currency0: Address;
  currency1: Address;
  fee: number;
  tickSpacing: number;
  hooks: Address;
}

/** Checks a request's shape. Protocol conditions (deadline, zero amount, recipient) are left to the router. */
export function checkRequest(r: SwapRequest): void {
  if (typeof r.poolId !== "string" || !isHex(r.poolId) || r.poolId.length !== 66) throw invalid("poolId is not a 32-byte hex value.");
  if (typeof r.zeroForOne !== "boolean") throw invalid("zeroForOne must be a boolean.");
  if (r.mode !== "exact-input" && r.mode !== "exact-output") throw invalid("mode must be exact-input or exact-output.");
  for (const [k, v, max] of [
    ["amount", r.amount, MAX_INT256],
    ["limit", r.limit, MAX_UINT256],
    ["deadline", r.deadline, MAX_UINT256],
  ] as const) {
    if (typeof v !== "bigint" || v < 0n || v > max) throw invalid(`${k} must be a non-negative integer in range.`);
  }
  checkAddress(r.recipient, "recipient");
  checkAddress(r.account, "account");
  if (r.reporter !== undefined) checkAddress(r.reporter, "reporter");
  if (r.hookData !== undefined && !isHex(r.hookData)) throw invalid("hookData is not hex.");
  if (r.sqrtPriceLimitX96 !== undefined && (typeof r.sqrtPriceLimitX96 !== "bigint" || r.sqrtPriceLimitX96 < 0n || r.sqrtPriceLimitX96 >= 1n << 160n)) {
    throw invalid("sqrtPriceLimitX96 is out of range.");
  }
}

/** The calldata of AssayRouter.swap for a request. The default price limit is the extreme in the swap direction. */
export function encodeSwap(r: SwapRequest, key: PoolKey): Hash {
  const exactInput = r.mode === "exact-input";
  return encodeFunctionData({
    abi: routerAbi,
    functionName: "swap",
    args: [
      {
        key,
        zeroForOne: r.zeroForOne,
        amountSpecified: exactInput ? -r.amount : r.amount, // < 0 exact input, > 0 exact output
        sqrtPriceLimitX96: r.sqrtPriceLimitX96 ?? (r.zeroForOne ? MIN_SQRT_PRICE + 1n : MAX_SQRT_PRICE - 1n),
        limitAmount: r.limit,
        recipient: getAddress(r.recipient),
        deadline: r.deadline,
        hookData: r.hookData ?? "0x",
        reporter: r.reporter ? getAddress(r.reporter) : zeroAddress, // zero: the router names msg.sender
      },
    ],
  });
}

/**
 * ERC-20 approve for the router. The router pulls the input with transferFrom(trader, PoolManager, amount), where
 * the trader is the account that sends the swap: the approval is sent from that same account, with the router as
 * spender. The amount is exactly what the swap may pull: the amount for exact input, the limit for exact output.
 */
export function encodeApproval(token: Address, router: Address, amount: bigint): TxRequest {
  if (amount < 0n || amount > MAX_UINT256) throw invalid("amount is out of range.");
  return { to: checkAddress(token, "token"), data: encodeFunctionData({ abi: erc20Abi, functionName: "approve", args: [router, amount] }), value: 0n };
}

/** What a swap may pull from the trader: the exact amount, or the limit for exact output. */
export const inputNeeded = (r: SwapRequest) => (r.mode === "exact-input" ? r.amount : r.limit);

type LogIn = { address: Address; topics: readonly Hash[]; data: Hash; logIndex?: number | null };

export interface RouterAddresses {
  router: Address;
  registry: Address;
  vault: Address;
}

/**
 * The outcome carried by a swap's logs. `hallmarkAt` gives the hallmark in force for an executed swap, given the
 * log index of its GuardedSwapExecuted event (the event does not carry it). Returns null when the logs hold no
 * guarded swap outcome for this pool.
 */
export async function outcomeFromLogs(
  logs: readonly LogIn[],
  request: Pick<SwapRequest, "poolId" | "zeroForOne" | "mode">,
  addresses: RouterAddresses,
  hallmarkAt: (logIndex: number | undefined) => Promise<Hallmark>,
): Promise<SwapOutcome | null> {
  const decoded = logs.map((l) => ({ l, d: decodeProtocolLog(l, addresses) }));
  const pool = request.poolId.toLowerCase();
  const executed = decoded.filter((x) => x.d?.eventName === "GuardedSwapExecuted" && String(x.d.args.poolId).toLowerCase() === pool);
  const detected = decoded.filter((x) => x.d?.eventName === "ViolationDetected" && String(x.d.args.poolId).toLowerCase() === pool);
  if (executed.length + detected.length > 1) {
    throw new AssayError({ kind: "unknown" }); // several guarded swaps on this pool in one transaction: ambiguous
  }
  const exactInput = request.mode === "exact-input";

  if (detected[0]) {
    const a = detected[0].d!.args;
    const evidenceHash = a.evidenceHash as Hash;
    const measurement = evidenceMeasurement(a.evidence as Evidence);
    const failed = decoded.some((x) => x.d?.eventName === "ViolationRecordingFailed" && x.d.args.evidenceHash === evidenceHash);
    if (failed) return { kind: "violation-not-recorded", evidenceHash, measurement };
    const recorded = decoded.find((x) => x.d?.eventName === "ViolationRecorded" && x.d.args.evidenceHash === evidenceHash);
    if (!recorded) throw new AssayError({ kind: "unknown" }); // the router always emits one of the two
    return { kind: "violation-recorded", evidenceHash, reporter: a.reporter as Address, strikes: Number(recorded.d!.args.strikes), measurement };
  }

  if (executed[0]) {
    const a = executed[0].d!.args;
    const amountIn = a.amountIn as bigint;
    const amountOut = a.amountOut as bigint;
    const inputRefund = a.inputRefund as bigint;
    const baseline = a.baselineAmount as bigint;
    const h = await hallmarkAt(executed[0].l.logIndex ?? undefined);
    // AssayRouter: actual is the output for exact input, and amountIn - inputRefund for exact output.
    const actual = exactInput ? amountOut : amountIn - inputRefund;
    const measurement = measurementOf({
      baseline,
      actual,
      maxExtraBps: request.zeroForOne ? h.maxExtraBps0to1 : h.maxExtraBps1to0,
      hallmarkVersion: h.version,
      exactInput,
    });
    if (!withinBound(actual, measurement.bound, exactInput)) {
      // The router settles only within the bound; a mismatch means the hallmark read is wrong. Do not guess.
      throw new AssayError({ kind: "unknown" });
    }
    return { kind: "executed", amountIn, amountOut, inputRefund, measurement };
  }
  return null;
}
