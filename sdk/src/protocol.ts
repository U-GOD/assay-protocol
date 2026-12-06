// createAssayProtocol: the AssayProtocol implementation (SDK_BOUNDARY.md version 2) on a viem public client.
// The SDK never holds a wallet or a key (boundary rule 5): it builds transaction requests and decodes results.
import {
  createPublicClient,
  decodeEventLog,
  decodeFunctionResult,
  encodeAbiParameters,
  encodeEventTopics,
  encodeFunctionData,
  getAddress,
  type Hex,
  http,
  keccak256,
  type PublicClient,
  type Transport,
} from "viem";
import { erc20Abi, poolManagerAbi, registryAbi, resolverAbi, routerAbi, vaultAbi } from "./abi.js";
import { decodeError, decodeRevertData } from "./errors.js";
import { decodeProtocolLog, LogScanner, retryHeadLag, toProtocolEvents } from "./events.js";
import { dnsEncode, effectiveHallmark, hallmarkOf, permissionsOf, replayHallmark, statusOf } from "./hooks.js";
import { type Deployment, DeploymentError } from "./manifest.js";
import { AssayError, checkAddress, checkRequest, encodeApproval, encodeSwap, inputNeeded, invalid, outcomeFromLogs, type PoolKey } from "./swap.js";
import type {
  Address,
  AssayProtocol,
  Hallmark,
  Hash,
  HookDetail,
  HookSummary,
  NetworkInfo,
  PoolInfo,
  ProtocolError,
  ProtocolEvent,
  SwapOutcome,
  SwapPreview,
  SwapRequest,
  TokenInfo,
  TxRequest,
} from "./types.js";

export interface AssayConfig {
  deployment: Deployment;
  /** A viem transport (preferred), or an RPC URL. */
  transport?: Transport;
  rpcUrl?: string;
  /** Blocks per eth_getLogs request. Default 2,000. */
  logChunkSize?: bigint;
}

const DYNAMIC_FEE_FLAG = 0x800000;
const POOLS_SLOT = 6n; // StateLibrary.POOLS_SLOT
const LIQUIDITY_OFFSET = 3n; // StateLibrary.LIQUIDITY_OFFSET
const zero = "0x0000000000000000000000000000000000000000";

/** Converts any failure into an AssayError carrying a ProtocolError, so callers can read `kind` and `retryable`. */
function asAssayError(e: unknown): AssayError {
  if (e instanceof AssayError) return e;
  const carried = (e as { protocolError?: ProtocolError } | null)?.protocolError;
  return new AssayError(carried ?? decodeError(e));
}

async function guarded<T>(fn: () => Promise<T>): Promise<T> {
  try {
    return await fn();
  } catch (e) {
    throw asAssayError(e);
  }
}

export function createAssayProtocol(config: AssayConfig): AssayProtocol {
  const d = config.deployment;
  const transport = config.transport ?? (config.rpcUrl ? http(config.rpcUrl) : undefined);
  if (!transport) throw new DeploymentError("not-configured", "No RPC transport or URL was given.");
  const client = createPublicClient({ transport }) as PublicClient;
  const c = d.contracts;
  const addresses = { router: c.router, registry: c.registry, vault: c.vault };
  const chunk = config.logChunkSize ?? 2_000n;

  const protocolLogs = new LogScanner(client, [c.router, c.registry, c.vault], d.deploymentBlock, chunk);
  const initializeTopic = encodeEventTopics({ abi: poolManagerAbi, eventName: "Initialize" })[0] as Hash;
  const poolLogs = new LogScanner(client, [c.poolManager], d.deploymentBlock, chunk, initializeTopic);

  // Reads pinned to a block are retried while a load-balanced RPC serves them from a node that has not reached it.
  const read = <T>(address: Address, abi: readonly unknown[], functionName: string, args: readonly unknown[] = [], blockNumber?: bigint) =>
    retryHeadLag(() => client.readContract({ address, abi: abi as never, functionName: functionName as never, args: args as never, ...(blockNumber !== undefined ? { blockNumber } : {}) }) as Promise<T>);

  // ---------------------------------------------------------------- deployment
  let validated: Promise<void> | null = null;
  async function validate(): Promise<void> {
    const chainId = await client.getChainId();
    if (chainId !== d.chainId) {
      throw new DeploymentError("wrong-chain", `The RPC endpoint is on chain ${chainId}; the deployment is on chain ${d.chainId}.`);
    }
    const entries = Object.entries(c).filter(([, v]) => v !== undefined) as [keyof Deployment["contracts"], Address][];
    const codes = await Promise.all(entries.map(([, a]) => client.getCode({ address: a })));
    entries.forEach(([k, a], i) => {
      const code = codes[i];
      if (!code || code === "0x") throw new DeploymentError("missing-code", `No contract code at ${k} (${a}) on chain ${chainId}: there is no Assay deployment here.`);
      const expected = d.codeHashes?.[k];
      if (expected && keccak256(code).toLowerCase() !== expected.toLowerCase()) {
        throw new DeploymentError("missing-code", `The code at ${k} (${a}) does not match the expected code hash.`);
      }
    });
    const [manager, routerRegistry, registryRouter, registryVault, registryResolver, initialized, vaultRegistry] = await Promise.all([
      read<Address>(c.router, routerAbi, "manager"),
      read<Address>(c.router, routerAbi, "registry"),
      read<Address>(c.registry, registryAbi, "router"),
      read<Address>(c.registry, registryAbi, "vault"),
      read<Address>(c.registry, registryAbi, "resolver"),
      read<boolean>(c.registry, registryAbi, "initialized"),
      read<Address>(c.vault, vaultAbi, "registry"),
    ]);
    const same = (x: string, y: string) => x.toLowerCase() === y.toLowerCase();
    const checks: [boolean, string][] = [
      [same(manager, c.poolManager), "router.manager() is not the manifest's PoolManager"],
      [same(routerRegistry, c.registry), "router.registry() is not the manifest's registry"],
      [same(registryRouter, c.router), "registry.router() is not the manifest's router"],
      [same(registryVault, c.vault), "registry.vault() is not the manifest's vault"],
      [same(registryResolver, c.resolver), "registry.resolver() is not the manifest's resolver"],
      [initialized, "the registry is not initialized"],
      [same(vaultRegistry, c.registry), "vault.registry() is not the manifest's registry"],
    ];
    const bad = checks.filter(([ok]) => !ok).map(([, m]) => m);
    if (bad.length) throw new DeploymentError("wiring", `The contracts at the manifest addresses are not one Assay deployment: ${bad.join("; ")}.`);
  }
  /** Validates once per instance. A failure is not cached, so a later call tries again (RPC errors are transient). */
  async function ready(): Promise<void> {
    if (!validated) validated = validate().catch((e) => {
      validated = null;
      throw e;
    });
    return validated;
  }
  const head = () => client.getBlockNumber({ cacheTime: 0 });
  const prov = (blockNumber: bigint) => ({ source: "chain" as const, chainId: d.chainId, blockNumber });

  // ---------------------------------------------------------------- hooks
  async function registeredHooks(to: bigint): Promise<Address[]> {
    const logs = await protocolLogs.scanTo(to);
    const seen = new Set<string>();
    const out: Address[] = [];
    for (const l of logs) {
      const x = decodeProtocolLog(l as never, addresses);
      if (x?.eventName === "HookRegistered") {
        const h = getAddress(x.args.hook as string);
        if (!seen.has(h)) {
          seen.add(h);
          out.push(h);
        }
      }
    }
    return out;
  }

  // ENS names (M4.4): on a public deployment whose manifest names its parent label (Deploy.s.sol), a hook's name is
  // <label>.<parent>.eth. It is reported as canonical only if the deployed AssayResolver's own canonicalHook(name),
  // which checks the live ENS routing and the registry's sole routing roles, returns the same hook. Local stacks stub
  // ENS and report no names.
  const parentName = d.kind === "public" && d.parentLabel ? `${d.parentLabel}.eth` : undefined;
  async function ensName(hook: Address, label: string, block: bigint): Promise<{ name?: string; canonical?: { checked: boolean; ok: boolean } }> {
    if (!parentName) return {};
    const name = `${label}.${parentName}`;
    try {
      const [canonical] = await read<readonly [Address, number]>(c.resolver, resolverAbi, "canonicalHook", [dnsEncode(name)], block);
      return { name, canonical: { checked: true, ok: getAddress(canonical) === hook } };
    } catch {
      return { name, canonical: { checked: false, ok: false } };
    }
  }

  type RawRecord = {
    label: string; operator: Address; codeHash: Hash; status: number; strikes: number; suspendedAt: bigint;
    recordsResolver: Address; active: Hallmark; pending: Hallmark; eta: bigint;
  };
  async function hookState(hook: Address, block: bigint) {
    const [rec, guard, pending, bond, bonded] = await Promise.all([
      read<RawRecord>(c.registry, registryAbi, "record", [hook], block),
      read<readonly [number, Hallmark, boolean, boolean]>(c.registry, registryAbi, "guardView", [hook], block),
      read<readonly [Hallmark, bigint]>(c.registry, registryAbi, "pendingHallmark", [hook], block),
      read<{ amount: bigint; unbondingAt: bigint; frozenAt: bigint; reporter: Address }>(c.vault, vaultAbi, "bondOf", [hook], block),
      read<boolean>(c.vault, vaultAbi, "isBonded", [hook], block),
    ]);
    const status = statusOf(Number(rec.status));
    if (!status) return null;
    const [, effective, codeMatches, guardBonded] = guard;
    const ens = await ensName(hook, rec.label, block);
    const summary: HookSummary = {
      ...prov(block),
      hook,
      label: rec.label,
      ...(ens.name ? { name: ens.name } : {}),
      operator: getAddress(rec.operator),
      status,
      strikes: Number(rec.strikes),
      guardable: status === "active" && codeMatches && guardBonded,
      ...(status === "active" ? { activeHallmark: hallmarkOf(effective) } : {}),
      ...(pending[1] !== 0n ? { pendingLoosening: { hallmark: hallmarkOf(pending[0]), eta: BigInt(pending[1]) } } : {}),
      bondWei: bonded ? BigInt(bond.amount) : 0n,
    };
    return { summary, rec, codeMatches, bond, ens };
  }

  // ---------------------------------------------------------------- pools and tokens
  const tokenCache = new Map<string, Promise<TokenInfo | null>>();
  function tokenInfo(address: Address): Promise<TokenInfo | null> {
    if (address === zero) return Promise.resolve({ address, symbol: "ETH", decimals: 18 });
    let p = tokenCache.get(address);
    if (!p) {
      p = Promise.all([read<number>(address, erc20Abi, "decimals"), read<string>(address, erc20Abi, "symbol").catch(() => "")])
        .then(([decimals, symbol]) => ({ address, symbol: symbol || `${address.slice(0, 6)}…${address.slice(-4)}`, decimals: Number(decimals) }))
        .catch(() => null); // no readable decimals: amounts cannot be shown, so the pool is not listed
      tokenCache.set(address, p);
    }
    return p;
  }

  const poolKeys = new Map<string, PoolKey>();

  async function pools(filterHook?: Address): Promise<PoolInfo[]> {
    await ready();
    const block = await head();
    const hooks = new Set((await registeredHooks(block)).map((h) => h.toLowerCase()));
    const logs = await poolLogs.scanTo(block);
    const out: PoolInfo[] = [];
    for (const l of logs) {
      let ev;
      try {
        ev = decodeEventLog({ abi: poolManagerAbi, topics: l.topics as never, data: l.data });
      } catch {
        continue;
      }
      if (ev.eventName !== "Initialize") continue;
      const a = ev.args;
      const hook = getAddress(a.hooks);
      if (!hooks.has(hook.toLowerCase())) continue;
      if (filterHook && hook.toLowerCase() !== filterHook.toLowerCase()) continue;
      const key: PoolKey = { currency0: getAddress(a.currency0), currency1: getAddress(a.currency1), fee: Number(a.fee), tickSpacing: Number(a.tickSpacing), hooks: hook };
      poolKeys.set(a.id.toLowerCase(), key);
      const [t0, t1, guard] = await Promise.all([
        tokenInfo(key.currency0),
        tokenInfo(key.currency1),
        read<readonly [number, Hallmark, boolean, boolean]>(c.registry, registryAbi, "guardView", [hook], block),
      ]);
      if (!t0 || !t1) continue;
      const dynamic = key.fee === DYNAMIC_FEE_FLAG;
      const guardable = Number(guard[0]) === 2 && guard[2] && guard[3];
      // The router's order: native currency, then guardability, then the static fee against the hallmark.
      const reason: PoolInfo["unsupportedReason"] =
        key.currency0 === zero ? "native-currency" : !guardable ? "hook-not-guardable" : !dynamic && key.fee > Number(guard[1].maxLpFeePips) ? "static-fee-above-hallmark" : undefined;
      out.push({
        ...prov(block),
        poolId: a.id as Hash,
        hook,
        currency0: t0,
        currency1: t1,
        fee: dynamic ? { dynamic: true } : { dynamic: false, staticPips: key.fee },
        tickSpacing: key.tickSpacing,
        supported: reason === undefined,
        ...(reason ? { unsupportedReason: reason } : {}),
      });
    }
    return out;
  }

  async function keyOf(poolId: Hash): Promise<PoolKey> {
    const k = poolKeys.get(poolId.toLowerCase());
    if (k) return k;
    await pools();
    const again = poolKeys.get(poolId.toLowerCase());
    if (!again) throw invalid(`Pool ${poolId} is not a pool of a registered hook on this deployment.`);
    return again;
  }

  // ---------------------------------------------------------------- swap state (stale previews)
  async function stateHash(r: SwapRequest, key: PoolKey, block: bigint): Promise<Hash> {
    const token = r.zeroForOne ? key.currency0 : key.currency1;
    const slot0 = keccak256(encodeAbiParameters([{ type: "bytes32" }, { type: "uint256" }], [r.poolId, POOLS_SLOT]));
    const liquidity = `0x${(BigInt(slot0) + LIQUIDITY_OFFSET).toString(16).padStart(64, "0")}` as Hash;
    const [guard, words, balance, allowance] = await Promise.all([
      retryHeadLag(() => client.call({ to: c.registry, data: encodeFunctionData({ abi: registryAbi, functionName: "guardView", args: [key.hooks] }), blockNumber: block })),
      retryHeadLag(() => client.call({ to: c.poolManager, data: encodeFunctionData({ abi: poolManagerAbi, functionName: "extsload", args: [[slot0, liquidity]] }), blockNumber: block })),
      token === zero ? Promise.resolve(0n) : read<bigint>(token, erc20Abi, "balanceOf", [r.account], block),
      token === zero ? Promise.resolve(0n) : read<bigint>(token, erc20Abi, "allowance", [r.account, c.router], block),
    ]);
    return keccak256(
      encodeAbiParameters(
        [{ type: "bytes" }, { type: "bytes" }, { type: "uint256" }, { type: "uint256" }],
        [guard.data ?? "0x", words.data ?? "0x", balance, allowance],
      ),
    );
  }

  // ---------------------------------------------------------------- the interface
  const protocol: AssayProtocol = {
    getNetwork: () =>
      guarded(async () => {
        await ready();
        const block = await head();
        const info: NetworkInfo = {
          ...prov(block),
          name: d.name,
          kind: d.kind,
          ens: parentName !== undefined, // local stacks stub ENS; see ensName
          ...(parentName ? { parentName } : {}),
          contracts: { router: c.router, registry: c.registry, vault: c.vault, resolver: c.resolver, ...(c.reviewResolver ? { reviewResolver: c.reviewResolver } : {}) },
          deploymentBlock: d.deploymentBlock,
        };
        return info;
      }),

    listHooks: () =>
      guarded(async () => {
        await ready();
        const block = await head();
        const hooks = await registeredHooks(block);
        const states = await Promise.all(hooks.map((h) => hookState(h, block)));
        return states.filter((s) => s !== null).map((s) => s!.summary);
      }),

    getHook: (hook) =>
      guarded(async () => {
        const h = checkAddress(hook, "hook");
        await ready();
        const block = await head();
        const s = await hookState(h, block);
        if (!s) return null;
        const [unbondDelay, bountyDelay, reinstateDelay] = await Promise.all([
          read<bigint>(c.vault, vaultAbi, "UNBOND_DELAY"),
          read<bigint>(c.vault, vaultAbi, "BOUNTY_DELAY"),
          read<bigint>(c.registry, registryAbi, "REINSTATE_DELAY"),
        ]);
        const b = s.bond;
        const unbondingAt = BigInt(b.unbondingAt);
        const frozenAt = BigInt(b.frozenAt);
        const suspendedAt = BigInt(s.rec.suspendedAt);
        const status = s.summary.status;
        const detail: HookDetail = {
          ...s.summary,
          codeHash: s.rec.codeHash,
          codeMatches: s.codeMatches,
          ...(s.ens.canonical ? { canonical: s.ens.canonical } : {}),
          ...(s.rec.recordsResolver !== zero ? { recordsResolver: getAddress(s.rec.recordsResolver) } : {}),
          permissions: permissionsOf(h),
          bond: {
            amountWei: BigInt(b.amount),
            ...(unbondingAt ? { unbondingAt, withdrawableAt: unbondingAt + BigInt(unbondDelay) } : {}),
            ...(frozenAt ? { frozenAt, settleableAt: frozenAt + BigInt(bountyDelay), reporter: getAddress(b.reporter) } : {}),
          },
          ...(suspendedAt && (status === "suspended" || status === "revoked") ? { suspendedAt } : {}),
          ...(status === "suspended" ? { reinstateAt: suspendedAt + BigInt(reinstateDelay) } : {}),
          // Revoked by strikes (recordViolation at MAX_STRIKES) or by the operator (retire).
          ...(status === "revoked" ? { revocation: s.summary.strikes >= 3 ? ("violations" as const) : ("retired" as const) } : {}),
        };
        return detail;
      }),

    listPools: (filter) =>
      guarded(async () => {
        const hook = filter?.hook !== undefined ? checkAddress(filter.hook, "hook") : undefined;
        return pools(hook);
      }),

    listEvents: (filter) =>
      guarded(async () => {
        await ready();
        const block = await head();
        const logs = await protocolLogs.scanTo(block);
        const hook = filter?.hook !== undefined ? checkAddress(filter.hook, "hook").toLowerCase() : undefined;
        const list = toProtocolEvents(logs, addresses, d.chainId).filter(
          (e: ProtocolEvent) =>
            (!hook || e.hook?.toLowerCase() === hook) &&
            (!filter?.types || filter.types.includes(e.type)) &&
            (filter?.fromBlock === undefined || e.blockNumber >= filter.fromBlock),
        );
        return filter?.limit ? list.slice(0, filter.limit) : list;
      }),

    getProtocolTotals: () =>
      guarded(async () => {
        await ready();
        const block = await head();
        const [totalBondedWei, totalClaimableWei, burnedWei] = await Promise.all([
          read<bigint>(c.vault, vaultAbi, "totalBonded", [], block),
          read<bigint>(c.vault, vaultAbi, "totalClaimable", [], block),
          read<bigint>(c.vault, vaultAbi, "burned", [], block),
        ]);
        return { ...prov(block), totalBondedWei, totalClaimableWei, burnedWei };
      }),

    getClaimable: (account) =>
      guarded(async () => {
        const a = checkAddress(account, "account");
        await ready();
        return read<bigint>(c.vault, vaultAbi, "claimable", [a]);
      }),

    getReviews: () =>
      guarded(async () => {
        throw new DeploymentError(
          "not-configured",
          c.reviewResolver
            ? "Reading reviews is not implemented in the SDK yet (M4.2 open item: reviewer discovery from the ENSv2 review resolver)."
            : "This deployment has no ENSv2 review resolver.",
        );
      }),

    getTokenState: (token, account) =>
      guarded(async () => {
        const t = checkAddress(token, "token");
        const a = checkAddress(account, "account");
        await ready();
        const [balance, allowance] = await Promise.all([read<bigint>(t, erc20Abi, "balanceOf", [a]), read<bigint>(t, erc20Abi, "allowance", [a, c.router])]);
        return { balance, allowance };
      }),

    previewSwap: (request) =>
      guarded(async () => {
        checkRequest(request);
        await ready();
        const key = await keyOf(request.poolId);
        const block = await head();
        const token = request.zeroForOne ? key.currency0 : key.currency1;
        const needed = inputNeeded(request);
        const hash = await stateHash(request, key, block);
        const base = { ...prov(block), baselineAvailable: true, stateHash: hash };

        let approvalCall: { account: Address; to: Address; data: Hex } | null = null;
        let needsApproval: SwapPreview["needsApproval"];
        if (token !== zero) {
          const [balance, allowance] = await Promise.all([
            read<bigint>(token, erc20Abi, "balanceOf", [request.account], block),
            read<bigint>(token, erc20Abi, "allowance", [request.account, c.router], block),
          ]);
          if (request.mode === "exact-input" && request.amount > 0n && balance < request.amount) {
            return { ...base, predicted: { kind: "failed", error: { kind: "token", reason: "insufficient-balance", token } } } satisfies SwapPreview;
          }
          if (allowance < needed) {
            needsApproval = { token, amount: needed };
            approvalCall = { account: request.account, ...encodeApproval(token, c.router, needed) };
          }
        }
        const swapCall = { account: request.account, to: c.router, data: encodeSwap(request, key) };
        const hallmarkCall = { to: c.registry, data: encodeFunctionData({ abi: registryAbi, functionName: "activeHallmark", args: [key.hooks] }) };
        const calls = [...(approvalCall ? [approvalCall] : []), swapCall, hallmarkCall];

        let result;
        try {
          result = await retryHeadLag(() => client.simulateBlocks({ blockNumber: block, validation: false, blocks: [{ calls }] }));
        } catch (e) {
          const pe = decodeError(e);
          const msg = pe.kind === "rpc" ? pe.message : "";
          if (/eth_simulateV1|method not found|not supported|does not exist|unsupported/i.test(msg)) {
            throw new DeploymentError("unsupported-rpc", "This RPC endpoint does not support eth_simulateV1, so a guarded swap cannot be previewed with its baseline.");
          }
          throw e;
        }
        const results = result[0]!.calls as unknown as { status: "success" | "failure"; data: Hex; logs?: { address: Address; topics: Hash[]; data: Hash; logIndex: number }[] }[];
        const approvalResult = approvalCall ? results[0] : undefined;
        const swapResult = results[approvalCall ? 1 : 0]!;
        const hallmarkResult = results[approvalCall ? 2 : 1]!;
        const withApproval = (predicted: SwapOutcome): SwapPreview => ({ ...base, predicted, ...(needsApproval ? { needsApproval } : {}) });

        if (approvalResult && approvalResult.status !== "success") {
          return withApproval({ kind: "failed", error: { kind: "token", reason: "transfer-failed", token } });
        }
        if (swapResult.status !== "success") {
          return withApproval({ kind: "failed", error: decodeRevertData(swapResult.data) });
        }
        const h = hallmarkOf(decodeFunctionResult({ abi: registryAbi, functionName: "activeHallmark", data: hallmarkResult.data }) as never);
        const outcome = await outcomeFromLogs(swapResult.logs ?? [], request, addresses, async () => h);
        if (!outcome) return withApproval({ kind: "failed", error: { kind: "unknown" } });
        return withApproval(outcome);
      }),

    isPreviewCurrent: (request, preview) =>
      guarded(async () => {
        checkRequest(request);
        await ready();
        const key = await keyOf(request.poolId);
        const block = await head();
        return (await stateHash(request, key, block)) === preview.stateHash;
      }),

    buildApproval: (token: Address, amount: bigint): TxRequest => {
      try {
        return encodeApproval(token, c.router, amount);
      } catch (e) {
        throw asAssayError(e);
      }
    },

    buildSwap: (request: SwapRequest): TxRequest => {
      try {
        checkRequest(request);
        const key = poolKeys.get(request.poolId.toLowerCase());
        if (!key) throw invalid("Unknown pool: call listPools or previewSwap first, so the pool key is read from the chain.");
        return { to: c.router, data: encodeSwap(request, key), value: 0n };
      } catch (e) {
        throw asAssayError(e);
      }
    },

    buildSettle: (hook: Address): TxRequest => {
      try {
        return { to: c.vault, data: encodeFunctionData({ abi: vaultAbi, functionName: "settle", args: [checkAddress(hook, "hook")] }), value: 0n };
      } catch (e) {
        throw asAssayError(e);
      }
    },

    decodeSwapReceipt: (receipt, request) =>
      guarded(async () => {
        checkRequest(request);
        if (receipt.status !== "success") {
          // A reverted transaction leaves no logs. Its reason is not in the receipt; nothing was recorded.
          return { kind: "failed", error: { kind: "unknown" } } satisfies SwapOutcome;
        }
        const key = await keyOf(request.poolId);
        const block = receipt.blockNumber;
        const outcome = await outcomeFromLogs(receipt.logs as never, request, addresses, async (logIndex) => {
          if (logIndex === undefined) throw invalid("The receipt's logs have no log index; the hallmark in force cannot be determined.");
          // The hallmark in force at the swap: the record at the end of the previous block, plus this block's
          // hallmark events before the swap, with the loosening ETA judged at this block's timestamp.
          // The receipt can come from a node ahead of the one that serves these reads, so a lagging node is retried.
          const [rec, blk, logs] = await Promise.all([
            read<RawRecord>(c.registry, registryAbi, "record", [key.hooks], block - 1n),
            retryHeadLag(() => client.getBlock({ blockNumber: block })),
            retryHeadLag(() => client.getLogs({ address: c.registry, fromBlock: block, toBlock: block })),
          ]);
          const events = logs
            .filter((l) => (l.logIndex ?? 0) < logIndex)
            .map((l) => decodeProtocolLog(l as never, addresses))
            .filter((x) => x && (x.eventName === "HallmarkActivated" || x.eventName === "HallmarkQueued") && String(x.args.hook).toLowerCase() === key.hooks.toLowerCase())
            .map((x) =>
              x!.eventName === "HallmarkActivated"
                ? { type: "activated" as const, hallmark: hallmarkOf(x!.args.hallmark as never) }
                : { type: "queued" as const, hallmark: hallmarkOf(x!.args.hallmark as never), eta: BigInt(x!.args.eta as bigint) },
            );
          const start = { active: hallmarkOf(rec.active), pending: hallmarkOf(rec.pending), eta: BigInt(rec.eta) };
          return effectiveHallmark(replayHallmark(start, events, blk.timestamp), blk.timestamp);
        });
        if (!outcome) return { kind: "failed", error: { kind: "unknown" } } satisfies SwapOutcome;
        return outcome;
      }),

    decodeError,
  };
  return protocol;
}
