"use client";

import { useEffect, useState } from "react";
import styles from "./ThemeToggle.module.css";

type Choice = "system" | "light" | "dark";

/** Theme choice: follow the system, or force light or dark. Stored per browser; works without storage. */
export function ThemeToggle() {
  const [choice, setChoice] = useState<Choice>("system");
  useEffect(() => {
    try {
      const saved = localStorage.getItem("assay-theme");
      if (saved === "light" || saved === "dark") setChoice(saved);
    } catch {
      /* storage unavailable: keep following the system */
    }
  }, []);
  function apply(next: Choice) {
    setChoice(next);
    const root = document.documentElement;
    if (next === "system") delete root.dataset.theme;
    else root.dataset.theme = next;
    try {
      if (next === "system") localStorage.removeItem("assay-theme");
      else localStorage.setItem("assay-theme", next);
    } catch {
      /* the choice still applies for this page view */
    }
  }
  return (
    <label className={styles.label}>
      <span className="visually-hidden">Theme</span>
      <select className={styles.select} value={choice} onChange={(e) => apply(e.target.value as Choice)}>
        <option value="system">System theme</option>
        <option value="light">Light</option>
        <option value="dark">Dark</option>
      </select>
    </label>
  );
}
