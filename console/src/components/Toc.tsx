"use client";

import { usePathname } from "next/navigation";
import { useEffect, useState } from "react";
import styles from "./Toc.module.css";

/** "On this page": the article's second-level headings, read from the rendered page. */
export function Toc({ articleId }: { articleId: string }) {
  const path = usePathname();
  const [items, setItems] = useState<{ id: string; text: string }[]>([]);
  useEffect(() => {
    const root = document.getElementById(articleId);
    const found = Array.from(root?.querySelectorAll("h2[id]") ?? []).map((h) => ({ id: h.id, text: h.textContent ?? "" }));
    setItems(found);
  }, [articleId, path]);
  if (items.length === 0) return null;
  return (
    <nav aria-label="On this page" className={styles.toc}>
      <p className={styles.heading}>On this page</p>
      <ul>
        {items.map((i) => (
          <li key={i.id}>
            <a href={`#${i.id}`}>{i.text}</a>
          </li>
        ))}
      </ul>
    </nav>
  );
}
