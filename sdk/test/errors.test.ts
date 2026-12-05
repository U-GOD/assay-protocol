import { encodeErrorResult, HttpRequestError, parseAbi, RpcRequestError, UserRejectedRequestError } from "viem";
import { describe, expect, it } from "vitest";
import { meterErrorsAbi, registryAbi, routerAbi, vaultAbi } from "../src/abi.js";
import { decodeError, decodeRevertData } from "../src/index.js";

const enc = (abi: readonly unknown[], errorName: string, args: readonly unknown[] = []) => (encodeErrorResult as (p: unknown) => `0x${string}`)({ abi, errorName, args });

describe("router and meter reverts", () => {
  const cases: [readonly unknown[], string, readonly unknown[], unknown][] = [
    [routerAbi, "DeadlineExpired", [], { kind: "refused", reason: "deadline-expired" }],
    [routerAbi, "ZeroAmount", [], { kind: "refused", reason: "zero-amount" }],
    [routerAbi, "UnsupportedCurrency", [], { kind: "refused", reason: "unsupported-currency" }],
    [routerAbi, "InvalidRecipient", [], { kind: "refused", reason: "invalid-recipient" }],
    [routerAbi, "HookNotGuardable", [0], { kind: "refused", reason: "hook-not-active" }],
    [routerAbi, "HookNotGuardable", [1], { kind: "refused", reason: "code-hash-mismatch" }],
    [routerAbi, "HookNotGuardable", [2], { kind: "refused", reason: "not-bonded" }],
    [routerAbi, "LimitNotMet", [5n, 7n], { kind: "refused", reason: "limit-not-met", detail: { amount: 5n, limit: 7n } }],
    [routerAbi, "NonConforming", [0], { kind: "non-conforming", reason: "baseline-partial-fill" }],
    [routerAbi, "NonConforming", [1], { kind: "non-conforming", reason: "swap-failed" }],
    [routerAbi, "NonConforming", [2], { kind: "non-conforming", reason: "actual-partial-fill" }],
    [routerAbi, "NonConforming", [3], { kind: "non-conforming", reason: "unexpected-failure" }],
    [routerAbi, "NonConforming", [4], { kind: "non-conforming", reason: "pool-fee-above-hallmark" }],
    [meterErrorsAbi, "StepLimitExceeded", [256], { kind: "refused", reason: "meter-cap", detail: { maxSteps: 256 } }],
    [meterErrorsAbi, "CrossingLimitExceeded", [64], { kind: "refused", reason: "meter-cap", detail: { maxCrossings: 64 } }],
    [meterErrorsAbi, "PriceLimitAlreadyExceeded", [1n, 2n], { kind: "refused", reason: "meter-price-limit" }],
    [meterErrorsAbi, "PriceLimitOutOfBounds", [1n], { kind: "refused", reason: "meter-price-limit" }],
    [meterErrorsAbi, "InvalidLpFee", [2_000_000], { kind: "refused", reason: "meter-invalid-fee" }],
    [meterErrorsAbi, "InvalidFeeForExactOut", [], { kind: "refused", reason: "meter-invalid-fee" }],
    [meterErrorsAbi, "PoolNotInitialized", [], { kind: "refused", reason: "pool-not-initialized" }],
    [meterErrorsAbi, "AmountSpecifiedZero", [], { kind: "refused", reason: "zero-amount" }],
  ];
  for (const [abi, name, args, want] of cases) {
    it(`${name}(${args.join(",")})`, () => expect(decodeRevertData(enc(abi, name, args))).toMatchObject(want as object));
  }
  it("covers every Refusal and NonConformity of the boundary", () => {
    const got = new Set(cases.map(([, , , w]) => (w as { reason: string }).reason));
    for (const r of ["hook-not-active", "code-hash-mismatch", "not-bonded", "deadline-expired", "zero-amount", "unsupported-currency", "invalid-recipient", "limit-not-met", "meter-cap", "meter-price-limit", "meter-invalid-fee", "pool-not-initialized"]) expect(got).toContain(r);
    for (const r of ["baseline-partial-fill", "swap-failed", "actual-partial-fill", "unexpected-failure", "pool-fee-above-hallmark"]) expect(got).toContain(r);
  });
  it("never maps a router-internal violation payload, or an unknown enum value, to a violation", () => {
    expect(decodeRevertData(enc(routerAbi, "AssayViolation", [1n, 0n, 1n])).kind).toBe("unknown");
    expect(decodeRevertData(enc(routerAbi, "MeasuredSwapFailed")).kind).toBe("unknown");
    expect(decodeRevertData(enc(routerAbi, "HookNotGuardable", [9])).kind).toBe("unknown");
    expect(decodeRevertData(enc(routerAbi, "NonConforming", [9])).kind).toBe("unknown");
  });
});

describe("registry, vault, token and unknown reverts", () => {
  it("names registry and vault errors with their arguments", () => {
    expect(decodeRevertData(enc(registryAbi, "ReinstateTooEarly", [123n]))).toEqual({ kind: "registry", name: "ReinstateTooEarly", detail: { allowedAt: 123n } });
    expect(decodeRevertData(enc(vaultAbi, "SettleTooEarly", [9n]))).toEqual({ kind: "vault", name: "SettleTooEarly", detail: { availableAt: 9n } });
    // Shared selectors resolve to the router first: a guarded swap never reaches the vault.
    expect(decodeRevertData(enc(vaultAbi, "ZeroAmount"))).toEqual({ kind: "refused", reason: "zero-amount" });
  });
  it("recognizes the token pull failing", () => {
    expect(decodeRevertData(enc(parseAbi(["error Error(string)"]), "Error", ["TRANSFER_FROM_FAILED"]))).toEqual({ kind: "token", reason: "transfer-failed" });
  });
  it("keeps unrecognized data as unknown", () => {
    expect(decodeRevertData("0xdeadbeef")).toEqual({ kind: "unknown", data: "0xdeadbeef" });
    expect(decodeRevertData("0x")).toEqual({ kind: "unknown", data: "0x" });
  });
});

describe("decodeError", () => {
  it("finds revert data inside wrapped errors", () => {
    const data = enc(routerAbi, "DeadlineExpired");
    expect(decodeError({ name: "CallExecutionError", cause: { name: "RawContractError", data } })).toEqual({ kind: "refused", reason: "deadline-expired" });
    expect(decodeError({ cause: { cause: { data: { data } } } })).toEqual({ kind: "refused", reason: "deadline-expired" });
  });
  it("recognizes wallet rejections before anything else", () => {
    expect(decodeError(new UserRejectedRequestError(new Error("no")))).toMatchObject({ kind: "wallet" });
    expect(decodeError({ code: 4001, message: "User rejected" })).toMatchObject({ kind: "wallet" });
  });
  it("marks HTTP 429, 5xx and unreachable endpoints retryable, and 4xx not", () => {
    expect(decodeError(new HttpRequestError({ url: "http://x", status: 429 }))).toMatchObject({ kind: "rpc", retryable: true });
    expect(decodeError(new HttpRequestError({ url: "http://x", status: 503 }))).toMatchObject({ kind: "rpc", retryable: true });
    expect(decodeError(new HttpRequestError({ url: "http://x" }))).toMatchObject({ kind: "rpc", retryable: true });
    expect(decodeError(new HttpRequestError({ url: "http://x", status: 400 }))).toMatchObject({ kind: "rpc", retryable: false });
    expect(decodeError(new RpcRequestError({ body: {}, url: "http://x", error: { code: -32601, message: "method not found" } }))).toMatchObject({ kind: "rpc", retryable: false });
  });
  it("passes protocol errors through, and is unknown for anything else", () => {
    expect(decodeError({ kind: "refused", reason: "zero-amount" })).toEqual({ kind: "refused", reason: "zero-amount" });
    expect(decodeError(new Error("odd"))).toEqual({ kind: "unknown" });
    expect(decodeError(undefined)).toEqual({ kind: "unknown" });
  });
});
