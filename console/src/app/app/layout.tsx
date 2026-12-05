import type { Metadata } from "next";
import { AppBar } from "@/components/AppBar";
import { SkipLink } from "@/components/SkipLink";
import { getProtocol } from "@/protocol";
import styles from "./layout.module.css";

export const metadata: Metadata = { title: { default: "Application", template: "%s | Assay application" } };

export default function AppLayout({ children }: { children: React.ReactNode }) {
  const protocol = getProtocol();
  return (
    <>
      <SkipLink />
      <AppBar networkLabel={protocol ? "Connected to protocol data" : "No protocol data"} />
      <main id="main" tabIndex={-1} className={styles.main}>
        {children}
      </main>
    </>
  );
}
