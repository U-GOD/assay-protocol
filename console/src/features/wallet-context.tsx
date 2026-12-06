"use client";

import { type ComponentType, createContext, useCallback, useContext, useEffect, useState } from "react";
import { rpcUrlFor } from "@/config/networks";
import { useProtocolState, useRead } from "./data";
import { idleWallet, rememberedConnection, type Wallet } from "./swap/wallet";

interface BridgeProps {
  chainId: number;
  name: string;
  rpcUrl: string;
  onChange: (w: Wallet) => void;
}

interface WalletState {
  /** null when this build has no protocol data or no RPC endpoint for the deployment's chain. */
  wallet: Wallet | null;
  loadFailed: boolean;
  /** The deployment's chain, so a wallet on another chain can be asked to switch. */
  chainId?: number;
  chainName?: string;
}

const WalletContext = createContext<WalletState>({ wallet: null, loadFailed: false });

/**
 * One wallet connection for the whole application: the application bar and the swap form read the same state.
 * The wallet libraries (WalletBridge, wagmi) still load only on the first connect, or at once when this browser
 * remembers a connection.
 */
export function WalletProvider({ children }: { children: React.ReactNode }) {
  const state = useProtocolState();
  const network = useRead(["network"], (p) => p.getNetwork());
  const [Bridge, setBridge] = useState<ComponentType<BridgeProps> | null>(null);
  const [loading, setLoading] = useState(false);
  const [loadFailed, setLoadFailed] = useState(false);
  const [wallet, setWallet] = useState<Wallet | null>(null);
  const load = useCallback(() => {
    setLoading(true);
    setLoadFailed(false);
    import("./swap/WalletBridge")
      .then((m) => setBridge(() => m.default))
      .catch(() => setLoadFailed(true))
      .finally(() => setLoading(false));
  }, []);
  useEffect(() => {
    if (state.status !== "none" && rememberedConnection()) load();
  }, [load, state.status]);

  const n = network.data;
  const rpcUrl = n ? rpcUrlFor(n.chainId) : undefined;
  const value: WalletState =
    state.status === "none" || !n || !rpcUrl
      ? { wallet: null, loadFailed }
      : { wallet: wallet ?? idleWallet(load, loading || (Bridge !== null && !wallet)), loadFailed, chainId: n.chainId, chainName: n.name };

  return (
    <WalletContext.Provider value={value}>
      {Bridge && n && rpcUrl ? <Bridge chainId={n.chainId} name={n.name} rpcUrl={rpcUrl} onChange={setWallet} /> : null}
      {children}
    </WalletContext.Provider>
  );
}

export function useWallet(): WalletState {
  return useContext(WalletContext);
}
