import Link from "next/link";
import { ThemeToggle } from "./ThemeToggle";
import { Wordmark } from "./Wordmark";
import styles from "./DocsHeader.module.css";

export function DocsHeader() {
  return (
    <header className={styles.header}>
      <Wordmark />
      <span className={styles.section}>Documentation</span>
      <div className={styles.end}>
        <Link href="/app" className={styles.app}>Application</Link>
        <ThemeToggle />
      </div>
    </header>
  );
}
