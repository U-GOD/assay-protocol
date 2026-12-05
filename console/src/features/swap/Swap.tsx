"use client";

import Link from "next/link";
import { type ComponentType, useCallback, useEffect, useState } from "react";
import { rpcUrlFor, isLocalChain } from "@/config/networks";
import { useProtocolState, useRead } from "../data";
import { Empty, Loading, PageHead, ReadError, Unavailable } from "../ui";
import { SwapForm } from "./SwapForm";
import { idleWallet, rememberedConnection, type Wallet } from "./wallet";
import styles from "./swap.module.css";

interface BridgeProps {
  chainId: number;
  name: string;
  rpcUrl: string;
  onChange: (w: Wallet) => void;
}

const intro = "A single-hop swap through AssayRouter, measured against the hook's hallmark before it settles.";

/** Gates the swap screen on data, a configured RPC endpoint and a local chain, then mounts the wallet layer. */
export function Swap() {
  const state = useProtocolState();
  const [Bridge, setBridge] = useState<ComponentType<BridgeProps> | null>(null);
  const [loading, setLoading] = useState(false);
  const [loadFailed, setLoadFailed] = useState(false);
  const load = useCallback(() => {
    setLoading(true);
    setLoadFailed(false);
    import("./WalletBridge")
      .then((m) => setBridge(() => m.default))
      .catch(() => setLoadFailed(true))
      .finally(() => setLoading(false));
  }, []);
  const [wallet, setWallet] = useState<Wallet | null>(null);
  // A connection remembered by this browser is restored at once; otherwise the wallet libraries wait for a click.
  useEffect(() => {
    if (rememberedConnection()) load();
  }, [load]);
  const network = useRead(["network"], (p) => p.getNetwork());
  const hooks = useRead(["hooks"], (p) => p.listHooks());
  const pools = useRead(["pools", "all"], (p) => p.listPools());

  if (state.status === "none") {
    return (
      <>
        <PageHead title="Guarded swap">{intro}</PageHead>
        <Unavailable />
      </>
    );
  }
  const failed = network.isError ? network : hooks.isError ? hooks : pools.isError ? pools : null;
  if (failed) {
    return (
      <>
        <PageHead title="Guarded swap">{intro}</PageHead>
        <ReadError error={failed.error} retry={() => void failed.refetch()} />
      </>
    );
  }
  if (!network.data || !hooks.data || !pools.data) {
    return (
      <>
        <PageHead title="Guarded swap">{intro}</PageHead>
        <Loading label="Reading the deployment, hooks and pools." rows={5} />
      </>
    );
  }

  const n = network.data;
  const rpcUrl = rpcUrlFor(n.chainId);
  if (!isLocalChain(n.chainId) || !rpcUrl) {
    return (
      <>
        <PageHead title="Guarded swap">{intro}</PageHead>
        <Empty title="Swaps are not available on this network">
          {!isLocalChain(n.chainId)
            ? `Transactions on public networks stay disabled until an Assay deployment there is recorded. This build points at ${n.name} (chain ${n.chainId}).`
            : `No RPC endpoint is configured for chain ${n.chainId} in this build.`}
        </Empty>
      </>
    );
  }
  const usable = pools.data.filter((p) => p.supported);
  if (usable.length === 0) {
    return (
      <>
        <PageHead title="Guarded swap">{intro}</PageHead>
        <Empty title="No pool can be guarded on this network">
          A guarded swap needs a pool of two ERC-20 tokens whose hook is registered, active and bonded, with a fee within
          its hallmark. <Link href="/app/hooks">See the hooks</Link>
        </Empty>
      </>
    );
  }

  return (
    <>
      {Bridge ? <Bridge chainId={n.chainId} name={n.name} rpcUrl={rpcUrl} onChange={setWallet} /> : null}
      <PageHead title="Guarded swap">{intro}</PageHead>
      <div className={styles.layout}>
        <SwapForm network={n} hooks={hooks.data} pools={pools.data} wallet={wallet ?? idleWallet(load, loading || (Bridge !== null && !wallet))} walletLoadFailed={loadFailed} />
        <aside className={styles.scope} aria-labelledby="scope">
          <h2 id="scope">What is checked</h2>
          <ul>
            <li>Single-hop swaps through AssayRouter, between two ERC-20 tokens.</li>
            <li>The hook must be active, bonded and running its registered code.</li>
            <li>The result is compared with the pool&apos;s own curve at the hallmark&apos;s maximum fee.</li>
          </ul>
          <h2>Not supported</h2>
          <ul>
            <li>Custom-curve hooks, multi-hop routes and other routers.</li>
            <li>Native ETH pairs, fee-on-transfer and rebasing tokens.</li>
            <li>Swaps beyond 256 meter steps or 64 tick crossings.</li>
          </ul>
          <p>
            A failed or refused swap is never a violation. <Link href="/docs/users/results">Reading the result</Link>
          </p>
        </aside>
      </div>
    </>
  );
}
