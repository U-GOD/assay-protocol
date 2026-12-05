import styles from "./SkipLink.module.css";

/** First focusable element on every page (WCAG 2.4.1). Targets the page's main landmark. */
export function SkipLink() {
  return (
    <a href="#main" className={styles.skip}>
      Skip to content
    </a>
  );
}
