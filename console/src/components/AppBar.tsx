"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { appNav } from "./nav";
import { ThemeToggle } from "./ThemeToggle";
import { WalletSlot } from "./WalletSlot";
import { Wordmark } from "./Wordmark";
import styles from "./AppBar.module.css";

/** Overview matches only itself; other sections also match their sub-pages (a hook detail is under Hooks). */
function current(path: string, href: string): boolean {
  return href === "/app" ? path === href : path === href || path.startsWith(`${href}/`);
}

export function AppBar({ networkLabel }: { networkLabel: string }) {
  const path = usePathname();
  return (
    <header className={styles.bar}>
      <div className={styles.shell}>
        <Wordmark href="/app" />
        <nav aria-label="Application" className={styles.nav}>
          <ul>
            {appNav.map((item) => (
              <li key={item.href}>
                <Link href={item.href} aria-current={current(path, item.href) ? "page" : undefined}>
                  {item.label}
                </Link>
              </li>
            ))}
          </ul>
        </nav>
        <div className={styles.meta}>
          <span className={styles.network} title={networkLabel}>
            <span className={styles.dot} aria-hidden="true" />
            {networkLabel}
          </span>
          <ThemeToggle />
          <WalletSlot />
        </div>
      </div>
    </header>
  );
}
