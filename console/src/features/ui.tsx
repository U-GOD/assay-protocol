"use client";

import Link from "next/link";
import { useState } from "react";
import { formatBlock, shortAddress } from "@/components/format";
import type { Provenance } from "@/protocol/boundary";
import { describeReadError } from "./errors";
import styles from "./app.module.css";

/** Page title, one sentence of purpose, and an optional line under it (usually the read-at line). */
export function PageHead({
  title,
  children,
  meta,
  label = "Protocol console",
}: {
  title: string;
  children?: React.ReactNode;
  meta?: React.ReactNode;
  label?: string;
}) {
  return (
    <header className={styles.head}>
      <p className={styles.kicker}>{label}</p>
      <h1 className={styles.title}>{title}</h1>
      {children ? <p className={styles.lede}>{children}</p> : null}
      {meta}
    </header>
  );
}

/** Where a panel's data came from (ARCHITECTURE.md section 5: every chain-derived panel shows its block). */
export function ReadAt({ data }: { data: Provenance }) {
  return (
    <p className={styles.readAt}>
      {data.source === "fixture" ? "Fixture data, not read from a chain." : `Read at block ${formatBlock(data.blockNumber)}.`}
    </p>
  );
}

/** Shown on every application screen when the build has no data adapter (SDK_BOUNDARY.md section 1, rule 4). */
export function Unavailable() {
  return (
    <section className={styles.state} aria-labelledby="unavailable">
      <h2 id="unavailable">Protocol data is not available in this build</h2>
      <p>
        The application reads hooks, hallmarks, bonds and guarded swaps through the Assay SDK. This build has no SDK
        connection and no network configured, so it shows no protocol data rather than invented values.
      </p>
      <p>
        Assay is deployed on Sepolia, a test network; build the application for Sepolia to read it, or run the{" "}
        <Link href="/docs/developers/devstack">local stack</Link>, and read{" "}
        <Link href="/docs/networks">Networks and status</Link>.
      </p>
    </section>
  );
}

/** Skeleton rows in the table's own layout, with a sentence for assistive technology. */
export function Loading({ label, rows = 4 }: { label: string; rows?: number }) {
  return (
    <div className={styles.loading} role="status">
      <p>{label}</p>
      <div aria-hidden="true">
        {Array.from({ length: rows }, (_, i) => (
          <span key={i} className={styles.skeleton} />
        ))}
      </div>
    </div>
  );
}

export function ReadError({ error, retry }: { error: unknown; retry: () => void }) {
  const e = error as { kind?: string; reason?: string; message?: string } | null;
  if (e?.kind === "deployment" && e.reason === "not-configured") {
    // Not a failed read: the SDK states that this data is not available for the deployment, so retrying cannot help.
    return (
      <div className={styles.state} role="status">
        <h2>Not available yet</h2>
        <p>{e.message}</p>
      </div>
    );
  }
  return (
    <div className={`${styles.state} ${styles.error}`} role="alert">
      <h2>Could not read protocol data</h2>
      <p>{describeReadError(error)} Nothing shown here was changed.</p>
      <p>
        <button type="button" className={styles.button} onClick={retry}>
          Try again
        </button>
      </p>
    </div>
  );
}

export function Empty({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div className={styles.state}>
      <h2>{title}</h2>
      <p>{children}</p>
    </div>
  );
}

/**
 * An address in mono, truncated to `0x1234…abcd` with the full value available to screen readers, on hover, and
 * through the copy button (DESIGN_SYSTEM.md section 7). No explorer link: only networks with a verified explorer get one.
 */
export function AddressText({ value, copy = false, full = false }: { value: string; copy?: boolean; full?: boolean }) {
  const [copied, setCopied] = useState(false);
  return (
    <span className={styles.address}>
      {full ? (
        <code className={styles.full}>{value}</code>
      ) : (
        <>
          <code title={value} aria-hidden="true">
            {shortAddress(value)}
          </code>
          <span className="visually-hidden">{value}</span>
        </>
      )}
      {copy ? (
        <button
          type="button"
          className={styles.copy}
          aria-label={`Copy ${value}`}
          onClick={() => {
            void navigator.clipboard?.writeText(value).then(() => setCopied(true));
          }}
        >
          {copied ? "Copied" : "Copy"}
        </button>
      ) : null}
    </span>
  );
}

export interface ReadoutRow {
  quantity: string;
  source: string;
  value: React.ReactNode;
}

/** The readout pattern: quantity, where the number came from, and the value in tabular mono. */
export function Readout({ caption, rows }: { caption: string; rows: ReadoutRow[] }) {
  return (
    <table className={`${styles.table} ${styles.readout}`}>
      <caption className="visually-hidden">{caption}</caption>
      <thead>
        <tr>
          <th scope="col">Quantity</th>
          <th scope="col">Source</th>
          <th scope="col" className={styles.num}>
            Value
          </th>
        </tr>
      </thead>
      <tbody>
        {rows.map((r) => (
          <tr key={r.quantity}>
            <th scope="row">{r.quantity}</th>
            <td className={styles.source}>{r.source}</td>
            <td className={styles.num}>{r.value}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}

/** A section with a title (h2) and optional read-at line. */
export function Panel({ id, title, meta, children }: { id: string; title: string; meta?: React.ReactNode; children: React.ReactNode }) {
  return (
    <section className={styles.panel} aria-labelledby={id}>
      <div className={styles.panelHead}>
        <h2 id={id}>{title}</h2>
        {meta}
      </div>
      {children}
    </section>
  );
}
