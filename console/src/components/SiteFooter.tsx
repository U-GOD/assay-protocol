import Link from "next/link";
import { repositoryUrl, siteNav } from "./nav";
import { Wordmark } from "./Wordmark";
import styles from "./SiteFooter.module.css";

export function SiteFooter() {
  return (
    <footer className={styles.footer}>
      <div className={styles.inner}>
        <div className={styles.brand}>
          <Wordmark />
          <p>On-chain execution assurance for Uniswap v4.</p>
        </div>
        <nav aria-label="Footer">
          <ul className={styles.links}>
            {siteNav.map((item) => (
              <li key={item.href}>
                <Link href={item.href}>{item.label}</Link>
              </li>
            ))}
            <li><Link href="/app">Application</Link></li>
            <li><a href={repositoryUrl}>Source code</a></li>
          </ul>
        </nav>
        <p className={styles.legal}>
          Contracts are MIT licensed, except CurveMeter, which is BUSL-1.1 because it derives from Uniswap v4-core.
          No external audit has been performed. Deployed on Sepolia, a test network; nothing is deployed on Ethereum mainnet.
        </p>
      </div>
    </footer>
  );
}
