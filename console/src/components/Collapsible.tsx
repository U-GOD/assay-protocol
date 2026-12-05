"use client";

import { usePathname } from "next/navigation";
import { useEffect, useId, useRef, useState } from "react";
import styles from "./Collapsible.module.css";

/**
 * Navigation that is always visible from 960 px and collapses behind a button below it. Closed by default on narrow
 * screens; closes on navigation and on Escape (focus returns to the button). `overlay` places the open panel over the
 * page (site header); `inline` pushes content down (documentation sidebar).
 */
export function Collapsible({ label, variant, children }: { label: string; variant: "overlay" | "inline"; children: React.ReactNode }) {
  const [open, setOpen] = useState(false);
  const id = useId();
  const button = useRef<HTMLButtonElement>(null);
  const path = usePathname();
  useEffect(() => setOpen(false), [path]);
  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        setOpen(false);
        button.current?.focus();
      }
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [open]);
  return (
    <div className={`${styles.root} ${styles[variant]}`}>
      <button ref={button} type="button" className={styles.toggle} aria-expanded={open} aria-controls={id} onClick={() => setOpen((o) => !o)}>
        {label}
      </button>
      <div id={id} className={styles.panel} data-open={open}>
        {children}
      </div>
    </div>
  );
}
