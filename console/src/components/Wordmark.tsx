import Link from "next/link";
import { LogoMark } from "./LogoMark";
import styles from "./Wordmark.module.css";

/** Brand lockup: the calibrated A mark and the Assay wordmark. One source for every route tree. */
export function Wordmark({ href = "/", size = 28 }: { href?: string; size?: number }) {
  return (
    <Link href={href} className={styles.wordmark} aria-label="Assay home">
      <LogoMark size={size} />
      <span className={styles.text}>Assay</span>
    </Link>
  );
}
