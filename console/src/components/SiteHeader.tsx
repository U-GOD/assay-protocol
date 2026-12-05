import { ButtonLink } from "./ButtonLink";
import { Collapsible } from "./Collapsible";
import { SiteNavLinks } from "./SiteNavLinks";
import { Wordmark } from "./Wordmark";
import styles from "./SiteHeader.module.css";

export function SiteHeader() {
  return (
    <header className={styles.header}>
      <div className={styles.inner}>
        <Wordmark />
        <nav aria-label="Site" className={styles.nav}>
          <Collapsible label="Menu" variant="overlay">
            <SiteNavLinks />
          </Collapsible>
        </nav>
        <span className={styles.cta}>
          <ButtonLink href="/app">Open the app</ButtonLink>
        </span>
      </div>
    </header>
  );
}
