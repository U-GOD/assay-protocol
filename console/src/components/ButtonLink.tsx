import Link from "next/link";
import styles from "./ButtonLink.module.css";

/** A link styled as a button. Primary for the one main action in a region; secondary otherwise. */
export function ButtonLink({ href, variant = "primary", children }: { href: string; variant?: "primary" | "secondary"; children: React.ReactNode }) {
  return (
    <Link href={href} className={`${styles.button} ${styles[variant]}`}>
      {children}
    </Link>
  );
}
