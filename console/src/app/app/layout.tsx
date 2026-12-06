import { parseManifest } from "@assay/sdk";
import type { Metadata } from "next";
import { AppBar } from "@/components/AppBar";
import { SkipLink } from "@/components/SkipLink";
import { ProtocolProvider } from "@/features/data";
import { FixtureBanner } from "@/features/FixtureBanner";
import { WalletProvider } from "@/features/wallet-context";
import { dataMode } from "@/protocol";
import styles from "./layout.module.css";

export const metadata: Metadata = { title: { default: "Application", template: "%s | Assay application" } };

/** The configured deployment's network, from the manifest inlined at build time (sdk mode only). */
function deploymentLabel(): string {
  try {
    const d = parseManifest(JSON.parse(process.env.NEXT_PUBLIC_ASSAY_MANIFEST || "null"));
    return `${d.name}, chain ${d.chainId}`;
  } catch {
    return "No protocol data";
  }
}

const sourceLabel = (mode: ReturnType<typeof dataMode>) => (mode === "fixture" ? "Fixture data" : mode === "sdk" ? deploymentLabel() : "No protocol data");

export default function AppLayout({ children }: { children: React.ReactNode }) {
  const mode = dataMode();
  return (
    <ProtocolProvider mode={mode}>
      <WalletProvider>
      <SkipLink />
      <div className={styles.top}>
        <AppBar networkLabel={sourceLabel(mode)} />
        {mode === "fixture" ? <FixtureBanner /> : null}
      </div>
      <main id="main" tabIndex={-1} className={`${styles.main} ${mode === "fixture" ? styles.withBanner : ""}`}>
        {children}
      </main>
      </WalletProvider>
    </ProtocolProvider>
  );
}
