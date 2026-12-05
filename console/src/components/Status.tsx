import styles from "./Status.module.css";

export type StatusTone = "ok" | "bad" | "warn" | "neutral";

/** A status word preceded by a square in its color. Color is never the only signal. */
export function Status({ tone, children }: { tone: StatusTone; children: React.ReactNode }) {
  return <span className={`${styles.status} ${styles[tone]}`}>{children}</span>;
}
