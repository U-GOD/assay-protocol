import styles from "./Callout.module.css";

/**
 * Two kinds only (DESIGN_SYSTEM.md section 7): "not-a-violation" explains outcomes that record nothing;
 * "limitation" states a boundary of the guarantee.
 */
export function Callout({ kind, title, children }: { kind: "not-a-violation" | "limitation"; title: string; children: React.ReactNode }) {
  return (
    <aside className={`${styles.callout} ${kind === "not-a-violation" ? styles.warn : styles.neutral}`} aria-label={title}>
      <p className={styles.title}>{title}</p>
      <div className={styles.body}>{children}</div>
    </aside>
  );
}
