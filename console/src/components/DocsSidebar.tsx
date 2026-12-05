"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import type { DocsSection } from "@/app/docs/nav";
import styles from "./DocsSidebar.module.css";

export function DocsSidebar({ sections }: { sections: readonly DocsSection[] }) {
  const path = usePathname();
  return (
    <nav aria-label="Documentation" className={styles.sidebar}>
      {sections.map((s) => (
        <div key={s.title} className={styles.section}>
          <p className={styles.heading}>{s.title}</p>
          <ul>
            {s.pages.map((p) => (
              <li key={p.href}>
                <Link href={p.href} aria-current={path === p.href ? "page" : undefined}>
                  {p.label}
                </Link>
              </li>
            ))}
          </ul>
        </div>
      ))}
    </nav>
  );
}
