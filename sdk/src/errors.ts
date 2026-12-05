// Error classification (SDK_BOUNDARY.md section 4): every router revert maps to `refused` or `non-conforming`,
// never to a violation. Wallet rejections, RPC failures and unknown revert data are kept apart.
import { decodeErrorResult, type Hex, isHex } from "viem";
import { meterErrorsAbi, registryAbi, routerAbi, vaultAbi } from "./abi.js";
import type { Hash, NonConformity, ProtocolError, Refusal } from "./types.js";

/** IAssayRouter.GuardFailure, in declaration order. */
const guardFailures: readonly Refusal[] = ["hook-not-active", "code-hash-mismatch", "not-bonded"];
/** IAssayRouter.NonConformity, in declaration order. */
const nonConformities: readonly NonConformity[] = [
  "baseline-partial-fill",
  "swap-failed",
  "actual-partial-fill",
  "unexpected-failure",
  "pool-fee-above-hallmark",
];

const refusalByName: Record<string, Refusal> = {
  DeadlineExpired: "deadline-expired",
  ZeroAmount: "zero-amount",
  UnsupportedCurrency: "unsupported-currency",
  InvalidRecipient: "invalid-recipient",
  AmountSpecifiedZero: "zero-amount",
  StepLimitExceeded: "meter-cap",
  CrossingLimitExceeded: "meter-cap",
  PriceLimitAlreadyExceeded: "meter-price-limit",
  PriceLimitOutOfBounds: "meter-price-limit",
  InvalidLpFee: "meter-invalid-fee",
  InvalidFeeForExactOut: "meter-invalid-fee",
  PoolNotInitialized: "pool-not-initialized",
};

type Detail = Record<string, bigint | number | string>;

function detailOf(args: readonly unknown[] | undefined, names: readonly string[]): Detail | undefined {
  if (!args || args.length === 0) return undefined;
  const d: Detail = {};
  args.forEach((v, i) => {
    const k = names[i] ?? `arg${i}`;
    d[k] = typeof v === "bigint" || typeof v === "number" || typeof v === "string" ? v : String(v);
  });
  return d;
}

/** Decodes against one contract's errors. viem always adds Error(string) and Panic(uint256); those are not
 *  contract errors and are handled separately. */
function tryDecode(abi: readonly unknown[], data: Hex) {
  try {
    const r = decodeErrorResult({ abi: abi as never, data });
    return r.errorName === "Error" || r.errorName === "Panic" ? null : r;
  } catch {
    return null;
  }
}

/**
 * Classifies revert data. Selectors shared by several contracts (InvalidAddress, NotOperator, ZeroAmount) resolve
 * in this order: router, CurveMeter, registry, vault. Guarded swaps reach only the first two, so a swap's revert is
 * never attributed to the registry or vault.
 */
export function decodeRevertData(data: Hex): ProtocolError {
  if (data === "0x" || data.length < 10) return { kind: "unknown", data: data as Hash };

  const r = tryDecode(routerAbi, data) ?? tryDecode(meterErrorsAbi, data);
  if (r) {
    const args = r.args as readonly unknown[] | undefined;
    if (r.errorName === "HookNotGuardable") {
      const reason = guardFailures[Number(args?.[0])];
      return reason ? { kind: "refused", reason } : { kind: "unknown", data: data as Hash };
    }
    if (r.errorName === "NonConforming") {
      const reason = nonConformities[Number(args?.[0])];
      return reason ? { kind: "non-conforming", reason } : { kind: "unknown", data: data as Hash };
    }
    if (r.errorName === "LimitNotMet") {
      return { kind: "refused", reason: "limit-not-met", detail: detailOf(args, ["amount", "limit"])! };
    }
    const refusal = refusalByName[r.errorName];
    if (refusal) {
      const names: Record<string, string[]> = {
        StepLimitExceeded: ["maxSteps"],
        CrossingLimitExceeded: ["maxCrossings"],
        PriceLimitAlreadyExceeded: ["sqrtPriceCurrentX96", "sqrtPriceLimitX96"],
        PriceLimitOutOfBounds: ["sqrtPriceLimitX96"],
        InvalidLpFee: ["lpFee"],
      };
      const detail = detailOf(args, names[r.errorName] ?? []);
      return detail ? { kind: "refused", reason: refusal, detail } : { kind: "refused", reason: refusal };
    }
    // Router-internal errors (AssayViolation, MeasuredSwapFailed, ...) never leave the router's own frames; seeing
    // one here means the data did not come from a guarded swap. It is not a violation.
    return { kind: "unknown", data: data as Hash };
  }

  for (const [kind, abi] of [
    ["registry", registryAbi],
    ["vault", vaultAbi],
  ] as const) {
    const x = tryDecode(abi, data);
    if (x) {
      const inputs = (abi as readonly { type: string; name?: string; inputs?: readonly { name?: string }[] }[]).find(
        (i) => i.type === "error" && i.name === x.errorName,
      )?.inputs;
      const detail = detailOf(x.args as readonly unknown[] | undefined, (inputs ?? []).map((i) => i.name ?? ""));
      return detail ? { kind, name: x.errorName, detail } : { kind, name: x.errorName };
    }
  }

  // Error(string) from solmate's SafeTransferLib when the router pulls the input token.
  try {
    const e = decodeErrorResult({ abi: [], data });
    if (e.errorName === "Error" && e.args?.[0] === "TRANSFER_FROM_FAILED") return { kind: "token", reason: "transfer-failed" };
  } catch {
    // not Error(string) or Panic
  }
  return { kind: "unknown", data: data as Hash };
}

interface ErrorLike {
  code?: unknown;
  name?: unknown;
  status?: unknown;
  message?: unknown;
  shortMessage?: unknown;
  data?: unknown;
  raw?: unknown;
  cause?: unknown;
  details?: unknown;
}

function* chain(error: unknown): Generator<ErrorLike> {
  let e: unknown = error;
  for (let depth = 0; e && typeof e === "object" && depth < 12; depth++) {
    yield e as ErrorLike;
    e = (e as ErrorLike).cause;
  }
}

function isProtocolError(e: unknown): e is ProtocolError {
  const kinds = ["refused", "non-conforming", "registry", "vault", "wallet", "rpc", "unknown", "deployment", "token", "invalid-request"];
  return typeof e === "object" && e !== null && kinds.includes((e as { kind?: unknown }).kind as string);
}

function revertDataOf(e: ErrorLike): Hex | undefined {
  for (const v of [e.raw, e.data, (e.data as { data?: unknown } | undefined)?.data]) {
    if (typeof v === "string" && isHex(v) && v.length >= 10) return v;
  }
  return undefined;
}

/** Messages that mean "try again later" rather than "this will never work". */
const transient = /timed? ?out|timeout|rate limit|too many requests|ECONNRESET|ECONNREFUSED|socket hang up|fetch failed|network error/i;

export function decodeError(error: unknown): ProtocolError {
  const carried = (error as { protocolError?: unknown } | null)?.protocolError;
  if (carried && isProtocolError(carried)) return carried;
  if (isProtocolError(error)) return error;
  const links = [...chain(error)];

  // 1. Wallet rejection (EIP-1193 code 4001), anywhere in the chain.
  if (links.some((e) => e.code === 4001 || e.name === "UserRejectedRequestError")) {
    return { kind: "wallet", message: "The request was rejected in the wallet." };
  }
  // 2. Revert data, from the innermost error that carries it.
  for (const e of [...links].reverse()) {
    const data = revertDataOf(e);
    if (data) return decodeRevertData(data);
  }
  // 3. Transport failures.
  for (const e of links) {
    const status = typeof e.status === "number" ? e.status : undefined;
    if (e.name === "HttpRequestError" || status !== undefined) {
      const retryable = status === 429 || (status !== undefined && status >= 500) || status === undefined;
      return { kind: "rpc", message: firstLine(e) ?? `The RPC endpoint answered with HTTP ${status}.`, retryable };
    }
    if (e.name === "TimeoutError") return { kind: "rpc", message: "The RPC request timed out.", retryable: true };
  }
  const top = links[0];
  // Rate limits and transient transport failures anywhere in the chain make the error retryable.
  const anyTransient = links.some((e) => e.code === 429 || e.status === 429 || transient.test(firstLine(e) ?? ""));
  if (top && (/Rpc.*Error$/.test(String(top.name)) || typeof top.code === "number")) {
    const inner = [...links].reverse().find((e) => firstLine(e));
    const msg = (inner && firstLine(inner)) ?? "The RPC request failed.";
    return { kind: "rpc", message: msg, retryable: anyTransient };
  }
  const msg = top ? firstLine(top) : undefined;
  if (msg && transient.test(msg)) return { kind: "rpc", message: msg, retryable: true };
  return { kind: "unknown" };
}

function firstLine(e: ErrorLike): string | undefined {
  const m = typeof e.shortMessage === "string" ? e.shortMessage : typeof e.message === "string" ? e.message : undefined;
  return m?.split("\n")[0];
}
