// The fixture adapter: an implementation of the boundary over static development data (SDK_BOUNDARY.md section 1,
// rule 3). Enabled only when NEXT_PUBLIC_ASSAY_DATA=fixture. It reads no chain, builds no transactions and decodes
// nothing. Scenarios make every screen state reachable for development and tests; they are chosen with the
// `?fixture=` query parameter and named in the fixture banner.
import type { Address, AssayProtocol, HookSummary, NetworkInfo, ProtocolError, SwapOutcome, TxRequest } from "../boundary";
import * as data from "./data";
import { prepared } from "./previews";

export { preparedAmounts } from "./previews";

export const fixtureScenarios = {
  default: "Default: eight hooks in every status, no ENS on this network",
  ens: "ENS available: names and canonical checks",
  empty: "Empty: deployed, no hooks registered yet",
  error: "Error: every read fails",
  slow: "Slow: every read takes three seconds",
  "no-review-resolver": "No review resolver on this network",
  "recording-fails": "A predicted violation is measured but not recorded",
  "call-only": "Simulation without a baseline (plain eth_call only)",
} as const;

export type FixtureScenario = keyof typeof fixtureScenarios;

export function resolveScenario(param: string | null | undefined): FixtureScenario {
  return param && param in fixtureScenarios ? (param as FixtureScenario) : "default";
}

const PARENT = "assay-fixture.eth";

function notAvailable(): never {
  throw new Error("The fixture adapter does not build settlement transactions.");
}

/** Balances every account has in fixture mode, in base units. */
const startBalance: Record<string, bigint> = {
  FXA: 100n * 10n ** 18n,
  FXB: 100n * 10n ** 18n,
  FXU: 100_000n * 10n ** 6n,
};

/** A transaction that calls nothing: fixture mode never encodes a protocol call (SDK_BOUNDARY.md section 1). */
const noOp = (to: Address): TxRequest => ({ to, data: "0x", value: 0n });

/** Recognizes a wallet rejection (EIP-1193 code 4001) anywhere in an error's cause chain. */
function rejectedByUser(error: unknown): boolean {
  for (let e: unknown = error, depth = 0; e && typeof e === "object" && depth < 8; depth++) {
    const x = e as { code?: unknown; name?: unknown; cause?: unknown };
    if (x.code === 4001 || x.name === "UserRejectedRequestError") return true;
    e = x.cause;
  }
  return false;
}

export function createFixtureProtocol(scenario: FixtureScenario = "default"): AssayProtocol {
  const empty = scenario === "empty";
  const ens = scenario === "ens";
  const delay = scenario === "slow" ? 3_000 : 0;

  const network: NetworkInfo = {
    ...data.network,
    ens,
    ...(ens ? { parentName: PARENT } : {}),
    contracts:
      scenario === "no-review-resolver"
        ? { ...data.network.contracts, reviewResolver: undefined }
        : data.network.contracts,
  };
  const withName = <T extends HookSummary>(h: T): T =>
    ens ? { ...h, name: `${h.label}.${PARENT}`, ...("codeHash" in h ? { canonical: { checked: true, ok: true } } : {}) } : h;
  const hooks = empty ? [] : data.hooks.map(withName);
  const events = empty ? [] : data.events;
  const pools = empty ? [] : data.pools;
  const reviews = empty || !network.contracts.reviewResolver ? [] : data.reviews;

  async function read<T>(value: () => T): Promise<T> {
    if (delay) await new Promise((r) => setTimeout(r, delay));
    if (scenario === "error") {
      const error: ProtocolError = {
        kind: "rpc",
        message: "Fixture scenario: the RPC endpoint answered with HTTP 503.",
        retryable: false,
      };
      throw error;
    }
    return value();
  }

  const allowance = new Map<string, bigint>(); // token:account
  let lastSwap: SwapOutcome | null = null;
  let lastAccount: Address | null = null; // buildApproval takes no account; it applies to the account last previewed

  const findPrepared = (r: Parameters<AssayProtocol["previewSwap"]>[0]) =>
    prepared.find((p) => p.pool === r.poolId && p.zeroForOne === r.zeroForOne && p.mode === r.mode && p.amount === r.amount);

  function predict(r: Parameters<AssayProtocol["previewSwap"]>[0]): SwapOutcome {
    const pool = pools.find((p) => p.poolId === r.poolId);
    if (!pool) return { kind: "failed", error: { kind: "unknown" } };
    if (!pool.supported) {
      if (pool.unsupportedReason === "native-currency") return { kind: "failed", error: { kind: "refused", reason: "unsupported-currency" } };
      if (pool.unsupportedReason === "static-fee-above-hallmark") return { kind: "failed", error: { kind: "non-conforming", reason: "pool-fee-above-hallmark" } };
      const h = hooks.find((x) => x.hook === pool.hook);
      const reason = h && h.status === "active" ? (h.codeMatches ? "not-bonded" : "code-hash-mismatch") : "hook-not-active";
      return { kind: "failed", error: { kind: "refused", reason } };
    }
    if (r.amount === 0n) return { kind: "failed", error: { kind: "refused", reason: "zero-amount" } };
    const hit = findPrepared(r);
    if (!hit) {
      // No prepared result: the screen reports a failed simulation instead of an invented outcome.
      throw { kind: "rpc", message: "Fixture mode has no prepared result for this pool, direction, mode and amount.", retryable: false } satisfies ProtocolError;
    }
    const o = hit.outcome;
    // The router checks the trader's own limit after measuring (LimitNotMet); the fixture does the same comparison.
    if (o.kind === "executed") {
      const short = r.mode === "exact-input" ? o.amountOut < r.limit : r.limit > 0n && o.amountIn > r.limit;
      if (short) {
        const amount = r.mode === "exact-input" ? o.amountOut : o.amountIn;
        return { kind: "failed", error: { kind: "refused", reason: "limit-not-met", detail: { amount, limit: r.limit } } };
      }
    }
    if (o.kind === "violation-recorded") {
      const reporter = r.reporter ?? r.account;
      return scenario === "recording-fails"
        ? { kind: "violation-not-recorded", evidenceHash: o.evidenceHash, measurement: o.measurement }
        : { ...o, reporter };
    }
    return o;
  }

  const inputToken = (r: Parameters<AssayProtocol["previewSwap"]>[0]) => {
    const pool = pools.find((p) => p.poolId === r.poolId)!;
    return r.zeroForOne ? pool.currency0 : pool.currency1;
  };

  const allowanceOf = (r: Parameters<AssayProtocol["previewSwap"]>[0]) =>
    allowance.get(`${inputToken(r).address.toLowerCase()}:${r.account.toLowerCase()}`) ?? 0n;
  /** The fixture's only state that changes is the allowance, so that is what a preview depends on. Not a hash. */
  const fixtureState = (r: Parameters<AssayProtocol["previewSwap"]>[0]): `0x${string}` => `0x${allowanceOf(r).toString(16).padStart(64, "0")}`;

  const summary = ({ codeHash, codeMatches, recordsResolver, permissions, bond, suspendedAt, reinstateAt, revocation, canonical, ...s }: (typeof hooks)[number]): HookSummary => s;
  const same = (a: Address, b: Address) => a.toLowerCase() === b.toLowerCase();

  return {
    getNetwork: () => read(() => network),
    listHooks: () => read(() => hooks.map(summary)),
    getHook: (hook) => read(() => hooks.find((h) => same(h.hook, hook)) ?? null),
    listPools: (filter) => read(() => pools.filter((p) => !filter?.hook || same(p.hook, filter.hook))),
    listEvents: (filter) =>
      read(() => {
        const list = events.filter(
          (e) =>
            (!filter?.hook || (e.hook !== undefined && same(e.hook, filter.hook))) &&
            (!filter?.types || filter.types.includes(e.type)) &&
            (filter?.fromBlock === undefined || e.blockNumber >= filter.fromBlock),
        );
        return filter?.limit ? list.slice(0, filter.limit) : list;
      }),
    getProtocolTotals: () =>
      read(() => (empty ? { ...data.totals, totalBondedWei: 0n, totalClaimableWei: 0n, burnedWei: 0n } : data.totals)),
    getClaimable: () => read(() => 0n),
    getReviews: (hook) => read(() => reviews.filter((r) => same(r.hook, hook))),
    getTokenState: (token, account) =>
      read(() => {
        const t = Object.values(data.tokens).find((x) => same(x.address, token));
        return {
          balance: t ? (startBalance[t.symbol] ?? 0n) : 0n,
          allowance: allowance.get(`${token.toLowerCase()}:${account.toLowerCase()}`) ?? 0n,
        };
      }),
    previewSwap: (request) =>
      read(() => {
        lastAccount = request.account;
        const predicted = predict(request);
        const token = inputToken(request);
        const needed = request.mode === "exact-input" ? request.amount : request.limit;
        const have = allowanceOf(request);
        const callOnly = scenario === "call-only";
        return {
          source: "fixture" as const,
          chainId: data.FIXTURE_CHAIN_ID,
          blockNumber: data.SNAPSHOT_BLOCK,
          predicted,
          baselineAvailable: !callOnly,
          stateHash: fixtureState(request),
          ...(predicted.kind !== "failed" && have < needed ? { needsApproval: { token: token.address, amount: needed } } : {}),
        };
      }),
    // Fixture approvals take effect when built: the fixture cannot see the chain. Rejecting the signature afterwards
    // therefore still leaves the fixture allowance set; real allowances come from the SDK in F7.
    buildApproval: (token, amount) => {
      const account = lastAccount;
      if (account) allowance.set(`${token.toLowerCase()}:${account.toLowerCase()}`, amount);
      return noOp(token);
    },
    buildSwap: (request) => {
      lastSwap = predict(request);
      return noOp(network.contracts.router);
    },
    buildSettle: notAvailable,
    isPreviewCurrent: async (request, preview) => preview.stateHash === fixtureState(request),
    decodeSwapReceipt: async (receipt) => {
      if (receipt.status === "reverted") return { kind: "failed", error: { kind: "unknown" } };
      return lastSwap ?? { kind: "failed", error: { kind: "unknown" } };
    },
    decodeError: (error) =>
      rejectedByUser(error)
        ? { kind: "wallet", message: "The request was rejected in the wallet." }
        : { kind: "rpc", message: error instanceof Error ? error.message.split("\n")[0]! : "The request failed.", retryable: false },
  };
}
