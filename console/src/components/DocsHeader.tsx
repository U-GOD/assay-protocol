import Link from "next/link";
import { DocsSearch } from "./DocsSearch";
import { ThemeToggle } from "./ThemeToggle";
import { Wordmark } from "./Wordmark";
import styles from "./DocsHeader.module.css";

export function DocsHeader() {
  return (
    <header className={styles.header}>
      <div className={styles.bar}>
        <div className={styles.brand}>
          <Wordmark />
          <span className={styles.section}>Documentation</span>
        </div>
        <div className={styles.searchSlot}>
          <DocsSearch />
        </div>
        <div className={styles.end}>
          <Link href="/" className={styles.app}>Site</Link>
          <Link href="/app" className={styles.app}>Application</Link>
          <ThemeToggle />
        </div>
      </div>
    </header>
  );
}
