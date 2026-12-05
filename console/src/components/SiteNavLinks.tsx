"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { siteNav } from "./nav";
import styles from "./SiteHeader.module.css";

export function SiteNavLinks() {
  const path = usePathname();
  return (
    <ul className={styles.links}>
      {siteNav.map((item) => (
        <li key={item.href}>
          <Link href={item.href} aria-current={path === item.href ? "page" : undefined}>
            {item.label}
          </Link>
        </li>
      ))}
      <li className={styles.appLink}>
        <Link href="/app">Open the app</Link>
      </li>
    </ul>
  );
}
