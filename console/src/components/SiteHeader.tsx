import Link from "next/link";
import { ButtonLink } from "./ButtonLink";
import { siteNav } from "./nav";
import { Wordmark } from "./Wordmark";
import styles from "./SiteHeader.module.css";

export function SiteHeader() {
  return (
    <header className={styles.header}>
      <div className={styles.inner}>
        <Wordmark />
        <nav aria-label="Site" className={styles.nav}>
          <ul>
            {siteNav.map((item) => (
              <li key={item.href}>
                <Link href={item.href}>{item.label}</Link>
              </li>
            ))}
          </ul>
        </nav>
        <ButtonLink href="/app">Open the app</ButtonLink>
      </div>
    </header>
  );
}
