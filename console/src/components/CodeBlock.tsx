"use client";

import { useRef, useState } from "react";
import styles from "./CodeBlock.module.css";

/** A code block with a keyboard-accessible copy button. Used for every fenced block in the documentation. */
export function CodeBlock(props: React.ComponentPropsWithoutRef<"pre">) {
  const ref = useRef<HTMLPreElement>(null);
  const [copied, setCopied] = useState(false);
  async function copy() {
    const text = ref.current?.innerText ?? "";
    try {
      await navigator.clipboard.writeText(text);
      setCopied(true);
      setTimeout(() => setCopied(false), 1600);
    } catch {
      setCopied(false);
    }
  }
  return (
    <div className={styles.wrap}>
      <pre ref={ref} {...props} className={styles.pre} tabIndex={0} />
      <button type="button" className={styles.copy} onClick={copy}>
        {copied ? "Copied" : "Copy"}
      </button>
      <span className="visually-hidden" aria-live="polite">
        {copied ? "Code copied to the clipboard" : ""}
      </span>
    </div>
  );
}
