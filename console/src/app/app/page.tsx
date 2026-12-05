import type { Metadata } from "next";
import Link from "next/link";
import { getProtocol } from "@/protocol";
import styles from "./page.module.css";

export const metadata: Metadata = { title: "Overview" };

export default function Overview() {
  const protocol = getProtocol();
  return (
    <>
      <h1 className={styles.title}>Overview</h1>
      {protocol === null ? (
        <section className={styles.empty} aria-labelledby="unavailable">
          <h2 id="unavailable">Protocol data is not available in this build</h2>
          <p>
            The application reads hooks, hallmarks, bonds and guarded swaps through the Assay SDK. This build has no
            SDK connection and no network configured, so it shows no protocol data rather than invented values.
          </p>
          <p>
            Assay is not deployed on a public network yet. Local development uses an Anvil chain with the repository
            contracts; the setup is described in the documentation as it becomes available.
          </p>
          <p>
            <Link href="/docs">Read what Assay checks and what it does not</Link>
          </p>
        </section>
      ) : null}
    </>
  );
}
