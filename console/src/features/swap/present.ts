// Presentation helpers for the swap screen: reading what the trader typed, naming tokens and amounts, and placing
// numbers on the scale. No protocol arithmetic: bounds, margins and outcomes come from the SDK.
import { formatUnitsTruncated, groupDigits } from "@/components/format";
import type { PoolInfo, TokenInfo } from "@/protocol/boundary";

export type Mode = "exact-input" | "exact-output";

/** Parses a decimal amount typed by the trader into base units. Null if malformed or too precise. */
export function parseAmount(text: string, decimals: number): bigint | null {
  const t = text.trim();
  const m = /^(\d+)(?:\.(\d*))?$/.exec(t);
  if (!m) return null;
  const frac = m[2] ?? "";
  if (frac.length > decimals) return null;
  return BigInt(m[1]!) * 10n ** BigInt(decimals) + BigInt(frac.padEnd(decimals, "0") || "0");
}

/** An amount in a token, truncated to at most six decimals, without trailing zeros. */
export function formatToken(value: bigint, token: TokenInfo): string {
  const text = formatUnitsTruncated(value, token.decimals, Math.min(token.decimals, 6));
  const trimmed = text.includes(".") ? text.replace(/\.?0+$/, "") : text;
  const [whole, frac] = trimmed.split(".");
  return `${groupDigits(whole!)}${frac ? `.${frac}` : ""} ${token.symbol}`;
}

export const inputToken = (p: PoolInfo, zeroForOne: boolean) => (zeroForOne ? p.currency0 : p.currency1);
export const outputToken = (p: PoolInfo, zeroForOne: boolean) => (zeroForOne ? p.currency1 : p.currency0);
/** The token the trader fixes: the input for exact input, the output for exact output. */
export const specifiedToken = (p: PoolInfo, zeroForOne: boolean, mode: Mode) => (mode === "exact-input" ? inputToken(p, zeroForOne) : outputToken(p, zeroForOne));
/** The token the measurement is in, and the trader's limit is in: the other side. */
export const unspecifiedToken = (p: PoolInfo, zeroForOne: boolean, mode: Mode) => (mode === "exact-input" ? outputToken(p, zeroForOne) : inputToken(p, zeroForOne));

/** A display domain and four ticks around the values, for the measurement scale. Geometry only. */
export function scaleFor(values: number[]): { domain: [number, number]; ticks: number[]; decimals: number } {
  const lo = Math.min(...values);
  const hi = Math.max(...values);
  const span = hi - lo || Math.abs(hi) * 0.001 || 1;
  const domain: [number, number] = [lo - span * 0.35, hi + span * 0.35];
  const step = (domain[1] - domain[0]) / 4;
  const ticks = [1, 2, 3].map((i) => domain[0] + step * i);
  const decimals = Math.min(8, Math.max(2, Math.ceil(-Math.log10(step)) + 1));
  return { domain, ticks, decimals };
}

const SECONDS = 60;
/** The deadline as unix seconds, from the client clock. The router rejects it once passed (DeadlineExpired). */
export function deadlineFrom(nowMs: number, minutes: number): bigint {
  return BigInt(Math.floor(nowMs / 1000) + minutes * SECONDS);
}
