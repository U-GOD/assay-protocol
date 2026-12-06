"use client";

import { useEffect, useState } from "react";
import { defineChain } from "viem";
import {
  createConfig,
  http,
  injected,
  useConnect,
  useConnection,
  useConnectors,
  useDisconnect,
  usePublicClient,
  useSendTransaction,
  useSwitchChain,
  WagmiProvider,
} from "wagmi";
import type { Wallet } from "./wallet";

interface Props {
  chainId: number;
  name: string;
  rpcUrl: string;
  onChange: (wallet: Wallet) => void;
}

/**
 * Browser wallets only (ARCHITECTURE.md section 2): the injected connector plus EIP-6963 discovery, no third-party
 * modal and no WalletConnect. One chain: the deployment's own. Renders nothing; it reports the wallet to the form,
 * which stays mounted (and keeps its values) while this module loads. Loaded on demand from Swap.tsx.
 */
export default function WalletBridge(props: Props) {
  const [config] = useState(() => {
    const chain = defineChain({
      id: props.chainId,
      name: props.name,
      nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 },
      rpcUrls: { default: { http: [props.rpcUrl] } },
    });
    return createConfig({
      chains: [chain],
      connectors: [injected()],
      multiInjectedProviderDiscovery: true,
      transports: { [chain.id]: http(props.rpcUrl) },
      ssr: true,
    });
  });
  // The QueryClientProvider is the application's (ProtocolProvider); wagmi shares that cache.
  return (
    <WagmiProvider config={config} reconnectOnMount>
      <Bridge {...props} />
    </WagmiProvider>
  );
}

/**
 * Wallets found through EIP-6963 are listed by name. The generic injected connector (window.ethereum) is listed
 * only when no wallet announced itself and window.ethereum exists, so a wallet never appears twice and a missing
 * wallet never appears as a button.
 */
function listed<T extends { id: string }>(connectors: readonly T[]): readonly T[] {
  const announced = connectors.filter((c) => c.id !== "injected");
  if (announced.length > 0) return announced;
  return typeof window !== "undefined" && "ethereum" in window && window.ethereum ? connectors : [];
}

function Bridge({ chainId, onChange }: Props) {
  const connection = useConnection();
  const connectors = useConnectors();
  const connect = useConnect();
  const disconnect = useDisconnect();
  const switchChain = useSwitchChain();
  const send = useSendTransaction();
  const client = usePublicClient({ chainId });

  useEffect(() => {
    const connected = connection.status === "connected";
    onChange({
      status: connected ? "connected" : connection.status === "connecting" || connection.status === "reconnecting" || connect.isPending ? "connecting" : "disconnected",
      ...(connected ? { address: connection.address, chainId: connection.chainId, connectorName: connection.connector.name } : {}),
      connectors: listed(connectors).map((c) => ({ id: c.uid, name: c.name })),
      ...(connect.error ? { connectError: connect.error } : {}),
      switching: switchChain.isPending,
      connect: (id) => {
        const c = connectors.find((x) => x.uid === id);
        if (c) connect.mutate({ connector: c, chainId });
      },
      disconnect: () => disconnect.mutate({}),
      switchChain: () => switchChain.mutate({ chainId }),
      send: (tx) => send.mutateAsync({ to: tx.to, data: tx.data, value: tx.value, chainId }),
      waitForReceipt: async (hash) => {
        if (!client) throw new Error("No RPC client for this chain.");
        const r = await client.waitForTransactionReceipt({ hash });
        return { status: r.status, blockNumber: r.blockNumber, logs: r.logs.map((l) => ({ address: l.address, topics: l.topics, data: l.data, logIndex: l.logIndex })) };
      },
    });
    // The mutation objects change identity every render; their state fields are the real dependencies.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [connection.status, connection.address, connection.chainId, connection.connector, connectors, connect.isPending, connect.error, switchChain.isPending, client, chainId]);

  return null;
}
