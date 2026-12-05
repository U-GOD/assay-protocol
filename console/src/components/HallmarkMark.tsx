import styles from "./HallmarkMark.module.css";

export interface HallmarkDisplay {
  version: number;
  /** Maximum LP fee in pips (1,000,000 = 100%). */
  maxLpFeePips: number;
  maxExtraBps0to1: number;
  maxExtraBps1to0: number;
}

/** Formats pips as a percentage with up to four decimals, without trailing zeros. */
export function formatPips(pips: number): string {
  return `${Number((pips / 10_000).toFixed(4))}%`;
}

/**
 * The declaration, drawn as an outlined mark. Never filled: a hallmark is a claim, not a measurement
 * (DESIGN_SYSTEM.md section 7). `pending` draws a queued loosening in the warning color.
 */
export function HallmarkMark({ hallmark, pending = false }: { hallmark: HallmarkDisplay; pending?: boolean }) {
  const label =
    `Hallmark version ${hallmark.version}: LP fee at most ${formatPips(hallmark.maxLpFeePips)}, ` +
    `extra cost at most ${hallmark.maxExtraBps0to1} basis points from token 0 to token 1 and ` +
    `${hallmark.maxExtraBps1to0} from token 1 to token 0${pending ? ", pending" : ""}`;
  return (
    <span className={`${styles.mark} ${pending ? styles.pending : ""}`} role="img" aria-label={label}>
      <span aria-hidden="true">v{hallmark.version}</span>
      <span aria-hidden="true">
        <span className={styles.k}>LP fee</span>≤ {formatPips(hallmark.maxLpFeePips)}
      </span>
      <span aria-hidden="true">
        <span className={styles.k}>0 to 1</span>≤ {hallmark.maxExtraBps0to1} bp
      </span>
      <span aria-hidden="true">
        <span className={styles.k}>1 to 0</span>≤ {hallmark.maxExtraBps1to0} bp
      </span>
    </span>
  );
}
