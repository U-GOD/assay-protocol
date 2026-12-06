"use client";

import { useState } from "react";
import { useWallet } from "@/features/wallet-context";
import styles from "./WalletButton.module.css";

/** The application bar's wallet control: connect, switch to the deployment's chain, or show the account. */
export function WalletButton() {
  const { wallet: w, chainId, chainName } = useWallet();
  const [open, setOpen] = useState(false);
  if (!w) return null;
  const busy = w.status === "loading" || w.status === "connecting";
  const account = w.status === "connected" ? w.address : undefined;
  const wrong = !!account && w.chainId !== chainId;
  const menu = open && !busy && !wrong && w.status !== "idle";
  const pick = (f: () => void) => () => {
    f();
    setOpen(false);
  };

  return (
    <div
      className={styles.root}
      onBlur={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget)) setOpen(false);
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape") setOpen(false);
      }}
    >
      <button
        type="button"
        className={`${styles.button} ${wrong ? styles.warn : account ? styles.account : ""}`}
        aria-disabled={busy || w.switching || undefined}
        aria-expanded={wrong ? undefined : open}
        title={wrong ? `Switch to ${chainName}` : account}
        onClick={() => {
          // Not disabled while busy: disabling the focused button would blur it and close the menu as it opens.
          if (busy || w.switching) return;
          if (wrong) return w.switchChain();
          if (w.status === "idle") w.connect();
          setOpen(!open);
        }}
      >
        {busy ? "Connecting…" : wrong ? "Wrong network" : account ? `${account.slice(0, 6)}…${account.slice(-4)}` : "Connect wallet"}
      </button>
      {menu ? (
        <div className={styles.menu}>
          {account ? (
            <button type="button" className={styles.item} onClick={pick(w.disconnect)}>
              Disconnect {w.connectorName}
            </button>
          ) : w.connectors.length ? (
            w.connectors.map((c) => (
              <button key={c.id} type="button" className={styles.item} onClick={pick(() => w.connect(c.id))}>
                {c.name}
              </button>
            ))
          ) : (
            <p className={styles.note}>No browser wallet found. Install one, such as MetaMask, then reload.</p>
          )}
        </div>
      ) : null}
    </div>
  );
}
