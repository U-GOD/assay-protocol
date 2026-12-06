// The wallet as the swap form sees it. The form does not import wagmi: the wallet libraries load only when the
// trader asks to connect (or a connection is remembered), through WalletBridge. Keys never reach this code.
import type { Address, Hash, TxRequest } from "@/protocol/boundary";

export interface Receipt {
  status: "success" | "reverted";
  blockNumber: bigint;
  logs: readonly { address: Address; topics: readonly Hash[]; data: Hash; logIndex: number }[];
}

export interface Wallet {
  /** idle: wallet libraries not loaded; loading: being loaded. */
  status: "idle" | "loading" | "disconnected" | "connecting" | "connected";
  address?: Address;
  chainId?: number;
  connectorName?: string;
  connectors: readonly { id: string; name: string }[];
  connectError?: unknown;
  switching: boolean;
  /** Loads the wallet libraries (idle) or connects with a discovered wallet (by id). */
  connect(id?: string): void;
  disconnect(): void;
  switchChain(): void;
  send(tx: TxRequest): Promise<Hash>;
  waitForReceipt(hash: Hash): Promise<Receipt>;
}

const notLoaded = () => Promise.reject(new Error("The wallet is not connected."));

export const idleWallet = (load: () => void, loading: boolean): Wallet => ({
  status: loading ? "loading" : "idle",
  connectors: [],
  switching: false,
  connect: load,
  disconnect: () => {},
  switchChain: () => {},
  send: notLoaded,
  waitForReceipt: notLoaded,
});

/** True when wagmi remembers an earlier connection in this browser, so the libraries should load at once. */
export function rememberedConnection(): boolean {
  try {
    return localStorage.getItem("wagmi.recentConnectorId") !== null;
  } catch {
    return false;
  }
}
