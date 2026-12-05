import type { Metadata } from "next";
import { AppBar } from "@/components/AppBar";
import { SkipLink } from "@/components/SkipLink";
import { ProtocolProvider } from "@/features/data";
import { FixtureBanner } from "@/features/FixtureBanner";
import { dataMode } from "@/protocol";
import styles from "./layout.module.css";

export const metadata: Metadata = { title: { default: "Application", template: "%s | Assay application" } };

const sourceLabel = { none: "No protocol data", fixture: "Fixture data", sdk: "No protocol data" } as const;

export default function AppLayout({ children }: { children: React.ReactNode }) {
  const mode = dataMode();
  return (
    <ProtocolProvider mode={mode}>
      <SkipLink />
      <div className={styles.top}>
        <AppBar networkLabel={sourceLabel[mode]} />
        {mode === "fixture" ? <FixtureBanner /> : null}
      </div>
      <main id="main" tabIndex={-1} className={`${styles.main} ${mode === "fixture" ? styles.withBanner : ""}`}>
        {children}
      </main>
    </ProtocolProvider>
  );
}
