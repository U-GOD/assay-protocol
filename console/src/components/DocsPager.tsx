"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { docsNav } from "@/app/docs/nav";
import styles from "./DocsPager.module.css";

const order = docsNav.flatMap((s) => s.pages);

/** Previous and next pages, in sidebar order. */
export function DocsPager() {
  const path = usePathname();
  const i = order.findIndex((p) => p.href === path);
  if (i < 0) return null;
  const prev = order[i - 1];
  const next = order[i + 1];
  return (
    <nav aria-label="Previous and next pages" className={styles.pager}>
      {prev ? (
        <Link href={prev.href} rel="prev" className={styles.prev}>
          <span className={styles.dir}>Previous</span>
          {prev.label}
        </Link>
      ) : (
        <span />
      )}
      {next ? (
        <Link href={next.href} rel="next" className={styles.next}>
          <span className={styles.dir}>Next</span>
          {next.label}
        </Link>
      ) : null}
    </nav>
  );
}
