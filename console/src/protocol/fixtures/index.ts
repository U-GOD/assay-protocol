// The fixture adapter: an implementation of the boundary over static development data (SDK_BOUNDARY.md section 1,
// rule 3). Enabled only when NEXT_PUBLIC_ASSAY_DATA=fixture. It reads no chain, builds no transactions and decodes
// nothing. Scenarios make every screen state reachable for development and tests; they are chosen with the
// `?fixture=` query parameter and named in the fixture banner.
import type { Address, AssayProtocol, HookSummary, NetworkInfo, ProtocolError } from "../boundary";
import * as data from "./data";

export const fixtureScenarios = {
  default: "Default: eight hooks in every status, no ENS on this network",
  ens: "ENS available: names and canonical checks",
  empty: "Empty: deployed, no hooks registered yet",
  error: "Error: every read fails",
  slow: "Slow: every read takes three seconds",
  "no-review-resolver": "No review resolver on this network",
} as const;

export type FixtureScenario = keyof typeof fixtureScenarios;

export function resolveScenario(param: string | null | undefined): FixtureScenario {
  return param && param in fixtureScenarios ? (param as FixtureScenario) : "default";
}

const PARENT = "assay-fixture.eth";

function notAvailable(): never {
  throw new Error("The fixture adapter does not read tokens, simulate, build transactions or decode receipts.");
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
    getTokenState: () => read(notAvailable),
    previewSwap: () => read(notAvailable),
    buildApproval: notAvailable,
    buildSwap: notAvailable,
    buildSettle: notAvailable,
    decodeSwapReceipt: notAvailable,
    decodeError: notAvailable,
  };
}
