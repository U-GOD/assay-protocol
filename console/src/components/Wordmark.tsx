import Link from "next/link";
import styles from "./Wordmark.module.css";

/** The Assay mark: a chamfered hallmark cartouche around an A, followed by the name. */
export function Wordmark({ href = "/", size = 20 }: { href?: string; size?: number }) {
  return (
    <Link href={href} className={styles.wordmark} aria-label="Assay home">
      <svg width={size} height={size} viewBox="0 0 22 22" aria-hidden="true" focusable="false">
        <path d="M4 1h14l3 3v14l-3 3H4l-3-3V4z" fill="none" stroke="currentColor" strokeWidth="2" />
        <path d="M6 15.5 11 5l5 10.5M7.8 12h6.4" fill="none" stroke="currentColor" strokeWidth="2" />
      </svg>
      <span>Assay</span>
    </Link>
  );
}
