// Hook state from registry and vault reads. Permission bits follow Uniswap v4-core Hooks.sol (pinned commit);
// the rejected set is AssayRegistry.REJECTED_HOOK_FLAGS (D-023).
import type { Address, Hallmark, HookPermissions, HookStatus } from "./types.js";

export const permissionBits: readonly [string, number][] = [
  ["beforeInitialize", 13],
  ["afterInitialize", 12],
  ["beforeAddLiquidity", 11],
  ["afterAddLiquidity", 10],
  ["beforeRemoveLiquidity", 9],
  ["afterRemoveLiquidity", 8],
  ["beforeSwap", 7],
  ["afterSwap", 6],
  ["beforeDonate", 5],
  ["afterDonate", 4],
  ["beforeSwapReturnDelta", 3],
  ["afterSwapReturnDelta", 2],
  ["afterAddLiquidityReturnDelta", 1],
  ["afterRemoveLiquidityReturnDelta", 0],
];

/** Bits 3, 1 and 0: AssayRegistry.REJECTED_HOOK_FLAGS. */
const REJECTED = (1 << 3) | (1 << 1) | (1 << 0);

export function permissionsOf(hook: Address): HookPermissions {
  const low = Number(BigInt(hook) & 0x3fffn);
  const flags = permissionBits.filter(([, bit]) => low & (1 << bit)).map(([name]) => name);
  const rejected = permissionBits.filter(([, bit]) => low & (1 << bit) & REJECTED).map(([name]) => name);
  return { flags, rejected };
}

/** IAssayRegistry.Status. None (0) is "not registered" and has no HookStatus. */
export function statusOf(code: number): HookStatus | null {
  return (["registered", "active", "suspended", "revoked"] as const)[code - 1] ?? null;
}

export function hallmarkOf(h: { maxLpFeePips: number; maxExtraBps0to1: number; maxExtraBps1to0: number; version: number }): Hallmark {
  return { version: Number(h.version), maxLpFeePips: Number(h.maxLpFeePips), maxExtraBps0to1: Number(h.maxExtraBps0to1), maxExtraBps1to0: Number(h.maxExtraBps1to0) };
}

/**
 * The hallmark in force, exactly as AssayRegistry._effective: a queued loosening takes effect, without an event,
 * once the block timestamp reaches its ETA.
 */
export function effectiveHallmark(state: { active: Hallmark; pending: Hallmark; eta: bigint }, timestamp: bigint): Hallmark {
  return state.eta !== 0n && timestamp >= state.eta ? state.pending : state.active;
}

/**
 * Replays registry hallmark events within one block onto the record as it was at the end of the previous block,
 * mirroring AssayRegistry.proposeHallmark (promote, then activate a tightening or queue a loosening).
 */
export function replayHallmark(
  start: { active: Hallmark; pending: Hallmark; eta: bigint },
  events: readonly ({ type: "activated"; hallmark: Hallmark } | { type: "queued"; hallmark: Hallmark; eta: bigint })[],
  timestamp: bigint,
): { active: Hallmark; pending: Hallmark; eta: bigint } {
  let s = { ...start };
  const empty: Hallmark = { version: 0, maxLpFeePips: 0, maxExtraBps0to1: 0, maxExtraBps1to0: 0 };
  for (const e of events) {
    if (s.eta !== 0n && timestamp >= s.eta) s = { active: s.pending, pending: empty, eta: 0n };
    s = e.type === "activated" ? { active: e.hallmark, pending: empty, eta: 0n } : { active: s.active, pending: e.hallmark, eta: e.eta };
  }
  return s;
}

/**
 * DNS wire format of an ENS name (ENSIP-10): each label prefixed by its length, then a zero byte. Assay labels and the
 * parent label are 1 to 63 bytes of [a-z0-9-], so no normalization is needed; anything else is refused.
 */
export function dnsEncode(name: string): `0x${string}` {
  let hex = "";
  for (const label of name.split(".")) {
    if (!/^[a-z0-9-]{1,63}$/.test(label)) throw new RangeError(`Not an Assay name label: ${JSON.stringify(label)}`);
    hex += label.length.toString(16).padStart(2, "0");
    for (const ch of label) hex += ch.charCodeAt(0).toString(16).padStart(2, "0");
  }
  return `0x${hex}00`;
}
