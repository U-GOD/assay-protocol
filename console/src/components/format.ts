// Display formatting for token amounts. Presentation only: values are truncated, never rounded, so a displayed
// amount never overstates what was measured or delivered.

/** `value` in base units with `decimals`, truncated to `places` decimal places. */
export function formatUnitsTruncated(value: bigint, decimals: number, places: number): string {
  if (!Number.isInteger(decimals) || decimals < 0 || !Number.isInteger(places) || places < 0) {
    throw new RangeError("decimals and places must be non-negative integers");
  }
  const negative = value < 0n;
  const abs = negative ? -value : value;
  const base = 10n ** BigInt(decimals);
  const whole = abs / base;
  const fraction = (abs % base).toString().padStart(decimals, "0").slice(0, places);
  const text = places > 0 && decimals > 0 ? `${whole}.${fraction.padEnd(places, "0")}` : `${whole}`;
  return negative ? `-${text}` : text;
}

/** Groups an integer string in threes with commas, for base-unit display. */
export function groupDigits(digits: string): string {
  return digits.replace(/\B(?=(\d{3})+(?!\d))/g, ",");
}

/** Wei as ETH, truncated (never rounded) to `places` decimals, without trailing zeros: "1 ETH", "0.5 ETH". */
export function formatEth(wei: bigint, places = 4): string {
  const [whole, fraction = "0"] = formatUnitsTruncated(wei, 18, places).split(".");
  const trimmed = fraction.replace(/0+$/, "");
  return `${groupDigits(whole ?? "0")}${trimmed ? `.${trimmed}` : ""} ETH`;
}

/** `0x1234…abcd`: the first four and last four hex digits. The last four carry a hook's permission bits. */
export function shortAddress(value: string): string {
  return value.length > 12 ? `${value.slice(0, 6)}…${value.slice(-4)}` : value;
}

/** Unix seconds as an unambiguous UTC date and time, for example "2026-12-01 14:05 UTC". */
export function formatUtc(seconds: bigint): string {
  const iso = new Date(Number(seconds) * 1000).toISOString();
  return `${iso.slice(0, 10)} ${iso.slice(11, 16)} UTC`;
}

/** A block number with grouped digits. */
export function formatBlock(block: bigint): string {
  return groupDigits(block.toString());
}

/** True for a 20-byte hex address. Format only; it says nothing about whether a hook exists there. */
export function isAddressFormat(value: string): value is `0x${string}` {
  return /^0x[0-9a-fA-F]{40}$/.test(value);
}
