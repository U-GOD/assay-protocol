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
