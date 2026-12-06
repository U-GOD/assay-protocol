// Log scanning and event decoding. A scan is all or nothing: listEvents and everything built on it (hooks, pools)
// either cover every block from the deployment block to the head they report, or reject with an `rpc` error that
// names the blocks not read. Progress is kept, so a retry continues where the failure stopped. Nothing polls.
import { decodeEventLog, type Hex, type Log, type PublicClient } from "viem";
import { poolManagerAbi, registryAbi, routerAbi, vaultAbi } from "./abi.js";
import { decodeError } from "./errors.js";
import { hallmarkOf } from "./hooks.js";
import { measurementOf } from "./measurement.js";
import type { Address, Hash, ProtocolError, ProtocolEvent } from "./types.js";

export class ScanError extends Error {
  readonly protocolError: ProtocolError;
  constructor(from: bigint, to: bigint, cause: unknown) {
    const inner = decodeError(cause);
    const retryable = inner.kind === "rpc" ? inner.retryable : true;
    const message = `Event scan incomplete: blocks ${from} to ${to} were not read (${inner.kind === "rpc" ? inner.message : "RPC error"}). No partial result is returned.`;
    super(message, { cause });
    this.name = "ScanError";
    this.protocolError = { kind: "rpc", message, retryable };
  }
}

const HEAD_LAG_ATTEMPTS = 4;
const HEAD_LAG_DELAY_MS = 1_500;

/** True when an RPC rejected a log range only because the serving node has not reached its last block yet. */
export function isHeadLag(e: unknown): boolean {
  const seen = new Set<unknown>();
  for (let x: unknown = e; x && typeof x === "object" && !seen.has(x); x = (x as { cause?: unknown }).cause) {
    seen.add(x);
    const m = String((x as { details?: unknown }).details ?? "") + " " + String((x as { message?: unknown }).message ?? "");
    if (/beyond current head|after last accepted block|block range .*(head|latest)|not processed yet|header not found/i.test(m)) return true;
  }
  return false;
}

/** Runs `read`, and runs it again while the RPC answers that the requested block is past the serving node's head. */
export async function retryHeadLag<T>(read: () => Promise<T>): Promise<T> {
  for (let attempt = 1; ; attempt++) {
    try {
      return await read();
    } catch (e) {
      if (attempt >= HEAD_LAG_ATTEMPTS || !isHeadLag(e)) throw e;
      await new Promise((r) => setTimeout(r, HEAD_LAG_DELAY_MS));
    }
  }
}

/** Incremental log reader for a fixed set of addresses (and optionally one event topic). */
export class LogScanner {
  private logs: Log[] = [];
  private scannedTo: bigint;
  private running: Promise<void> | null = null;

  constructor(
    private readonly client: PublicClient,
    private readonly addresses: readonly Address[],
    private readonly fromBlock: bigint,
    private readonly chunkSize: bigint,
    private readonly topic0?: Hash,
  ) {
    if (chunkSize < 1n) throw new RangeError("chunkSize must be at least 1");
    this.scannedTo = fromBlock - 1n;
  }

  get head(): bigint {
    return this.scannedTo;
  }

  /** Reads every block up to `to` that has not been read yet. Rejects with ScanError on the first failed chunk. */
  async scanTo(to: bigint): Promise<readonly Log[]> {
    while (this.running) await this.running.catch(() => {});
    if (to > this.scannedTo) {
      this.running = this.scan(to);
      try {
        await this.running;
      } finally {
        this.running = null;
      }
    }
    return this.logs.filter((l) => l.blockNumber !== null && l.blockNumber <= to);
  }

  private async scan(to: bigint) {
    for (let from = this.scannedTo + 1n; from <= to; from += this.chunkSize) {
      const end = from + this.chunkSize - 1n < to ? from + this.chunkSize - 1n : to;
      let chunk: Log[] | undefined;
      for (let attempt = 1; chunk === undefined; attempt++) {
        try {
          chunk = (await this.client.request({
            method: "eth_getLogs",
            params: [
              {
                address: [...this.addresses],
                fromBlock: `0x${from.toString(16)}`,
                toBlock: `0x${end.toString(16)}`,
                ...(this.topic0 ? { topics: [this.topic0] } : {}),
              },
            ],
          })) as unknown as Log[];
        } catch (e) {
          // A load-balanced RPC can report a head from one node and serve eth_getLogs from another that is a block
          // or two behind. That node rejects the range as past its head; wait for it to catch up and ask again.
          if (attempt >= HEAD_LAG_ATTEMPTS || !isHeadLag(e)) throw new ScanError(from, to, e);
          await new Promise((r) => setTimeout(r, HEAD_LAG_DELAY_MS));
        }
      }
      for (const raw of chunk) {
        const l = raw as unknown as Record<string, unknown>;
        this.logs.push({
          ...(raw as Log),
          blockNumber: BigInt(l.blockNumber as string),
          logIndex: Number(BigInt(l.logIndex as string)),
          transactionIndex: Number(BigInt(l.transactionIndex as string)),
        } as Log);
      }
      this.scannedTo = end;
    }
  }
}

const sources = [
  { abi: routerAbi, key: "router" },
  { abi: registryAbi, key: "registry" },
  { abi: vaultAbi, key: "vault" },
] as const;

type Decoded = { eventName: string; args: Record<string, unknown> };

export function decodeProtocolLog(log: { address: Address; topics: readonly Hash[]; data: Hash }, addresses: { router: Address; registry: Address; vault: Address }): Decoded | null {
  const a = log.address.toLowerCase();
  const src = sources.find((s) => addresses[s.key].toLowerCase() === a);
  if (!src) return null;
  try {
    return decodeEventLog({ abi: src.abi as never, topics: log.topics as [Hex, ...Hex[]], data: log.data }) as unknown as Decoded;
  } catch {
    return null; // events of these contracts that the SDK does not read (Initialized, RecordsResolverSet)
  }
}

/** Decodes scanned logs into ProtocolEvents, newest first. ViolationRecorded strikes attach to the violation. */
export function toProtocolEvents(logs: readonly Log[], addresses: { router: Address; registry: Address; vault: Address }, chainId: number): ProtocolEvent[] {
  const out: ProtocolEvent[] = [];
  const strikesByEvidence = new Map<string, number>();
  const decoded = logs.map((l) => ({ l, d: decodeProtocolLog(l as never, addresses) }));
  for (const { d } of decoded) {
    if (d?.eventName === "ViolationRecorded") strikesByEvidence.set(String(d.args.evidenceHash), Number(d.args.strikes));
  }
  for (const { l, d } of decoded) {
    if (!d) continue;
    const base = { source: "chain" as const, chainId, blockNumber: l.blockNumber!, txHash: l.transactionHash!, logIndex: l.logIndex! };
    const a = d.args;
    const hook = (a.hook as Address | undefined) ?? undefined;
    const withHook = hook ? { ...base, hook } : base;
    switch (d.eventName) {
      case "HookRegistered":
        out.push({ ...withHook, type: "hook-registered", label: a.label as string, operator: a.operator as Address });
        break;
      case "HookActivated":
        out.push({ ...withHook, type: "hook-activated" });
        break;
      case "HallmarkActivated":
        out.push({ ...withHook, type: "hallmark-activated", hallmark: hallmarkOf(a.hallmark as never) });
        break;
      case "HallmarkQueued":
        out.push({ ...withHook, type: "hallmark-queued", hallmark: hallmarkOf(a.hallmark as never), eta: a.eta as bigint });
        break;
      case "GuardedSwapExecuted":
        out.push({
          ...withHook,
          type: "guarded-swap",
          trader: a.trader as Address,
          amountIn: a.amountIn as bigint,
          amountOut: a.amountOut as bigint,
          inputRefund: a.inputRefund as bigint,
          baseline: a.baselineAmount as bigint,
        });
        break;
      case "ViolationDetected": {
        const strikes = strikesByEvidence.get(String(a.evidenceHash));
        out.push({
          ...withHook,
          type: "violation",
          reporter: a.reporter as Address,
          evidenceHash: a.evidenceHash as Hash,
          measurement: evidenceMeasurement(a.evidence as Evidence),
          ...(strikes !== undefined ? { strikes } : {}),
        });
        break;
      }
      case "ViolationRecordingFailed":
        out.push({ ...withHook, type: "violation-recording-failed", evidenceHash: a.evidenceHash as Hash });
        break;
      case "HookReinstated":
        out.push({ ...withHook, type: "hook-reinstated" });
        break;
      case "HookRetired":
        out.push({ ...withHook, type: "hook-retired" });
        break;
      case "HookRevoked":
        out.push({ ...withHook, type: "hook-revoked" });
        break;
      case "Bonded":
        out.push({ ...withHook, type: "bonded", amountWei: a.amount as bigint, totalWei: a.total as bigint });
        break;
      case "UnbondStarted":
        out.push({ ...withHook, type: "unbond-started" });
        break;
      case "UnbondCancelled":
        out.push({ ...withHook, type: "unbond-cancelled" });
        break;
      case "Withdrawn":
        out.push({ ...withHook, type: "withdrawn", amountWei: a.amount as bigint });
        break;
      case "Frozen":
        out.push({ ...withHook, type: "frozen", reporter: a.reporter as Address, amountWei: a.amount as bigint });
        break;
      case "Settled":
        out.push({ ...withHook, type: "settled", reporter: a.reporter as Address, bountyWei: a.bounty as bigint, burnedWei: a.burned as bigint });
        break;
      case "Claimed":
        out.push({ ...base, type: "claimed", account: a.account as Address, to: a.to as Address, amountWei: a.amount as bigint });
        break;
      default:
        break; // ViolationRecorded is folded into the violation; Initialized and RecordsResolverSet are not shown
    }
  }
  return out.sort((x, y) => (x.blockNumber === y.blockNumber ? y.logIndex - x.logIndex : x.blockNumber > y.blockNumber ? -1 : 1));
}

export interface Evidence {
  poolId: Hash;
  hook: Address;
  zeroForOne: boolean;
  amountSpecified: bigint;
  sqrtPriceLimitX96: bigint;
  hookDataHash: Hash;
  hallmarkVersion: number;
  maxLpFeePips: number;
  maxExtraBps: number;
  baselineAmount: bigint;
  actualAmount: bigint;
  boundAmount: bigint;
  meterVersion: number;
}

/** Measurement from ViolationEvidence. The emitted bound is checked against D-003. */
export function evidenceMeasurement(e: Evidence): ReturnType<typeof measurementOf> {
  return measurementOf({
    baseline: e.baselineAmount,
    actual: e.actualAmount,
    maxExtraBps: Number(e.maxExtraBps),
    hallmarkVersion: Number(e.hallmarkVersion),
    exactInput: e.amountSpecified < 0n,
    emittedBound: e.boundAmount,
  });
}

