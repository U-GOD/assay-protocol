"use client";

import Link from "next/link";
import { useProtocolState } from "./data";
import styles from "./FixtureBanner.module.css";

/**
 * Persistent and not dismissible (SDK_BOUNDARY.md section 1, rule 3). Rendered only in fixture builds. Desktop: part
 * of the sticky application header. Phones: pinned to the bottom edge, so it stays in view while the header scrolls.
 */
export function FixtureBanner() {
  const state = useProtocolState();
  const scenario = state.status === "ready" ? state.fixture : undefined;
  return (
    <div className={styles.banner} role="note" aria-label="Fixture data">
      <p>
        <strong>Development fixture data. Not protocol state.</strong>{" "}
        <span className={styles.detail}>
          {scenario ? `Scenario: ${scenario.description}. ` : ""}
          Nothing here was read from a chain.{" "}
          <Link href="/docs/developers/local#fixture-scenarios">About fixtures</Link>
        </span>
      </p>
    </div>
  );
}
