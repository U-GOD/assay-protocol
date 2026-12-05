"use client";

import { QueryClient, QueryClientProvider, useQuery } from "@tanstack/react-query";
import { createContext, useContext, useEffect, useState } from "react";
import type { AssayProtocol } from "@/protocol/boundary";
import { type DataMode, type LoadedProtocol, loadProtocol } from "@/protocol";
import { isRetryable } from "./errors";

type State =
  | { status: "none" }
  | { status: "loading" }
  | ({ status: "ready" } & LoadedProtocol);

const ProtocolContext = createContext<State>({ status: "none" });

/**
 * Loads the boundary implementation once per visit and provides one query cache for the application
 * (ARCHITECTURE.md sections 3 and 5): no window-focus refetching, no polling, data kept until a manual retry,
 * and automatic retries only for errors the SDK marks retryable (HTTP 429), at most three attempts.
 */
export function ProtocolProvider({ mode, children }: { mode: DataMode; children: React.ReactNode }) {
  const [client] = useState(
    () =>
      new QueryClient({
        defaultOptions: {
          queries: {
            refetchOnWindowFocus: false,
            refetchOnReconnect: false,
            staleTime: Number.POSITIVE_INFINITY,
            retry: (failures, error) => isRetryable(error) && failures < 3,
          },
        },
      }),
  );
  const [state, setState] = useState<State>(mode === "none" ? { status: "none" } : { status: "loading" });

  useEffect(() => {
    if (mode === "none") return;
    const param = new URLSearchParams(window.location.search).get("fixture");
    let live = true;
    loadProtocol(mode, param)
      .then((loaded) => live && setState(loaded ? { status: "ready", ...loaded } : { status: "none" }))
      .catch(() => live && setState({ status: "none" }));
    return () => {
      live = false;
    };
  }, [mode]);

  return (
    <QueryClientProvider client={client}>
      <ProtocolContext.Provider value={state}>{children}</ProtocolContext.Provider>
    </QueryClientProvider>
  );
}

export function useProtocolState(): State {
  return useContext(ProtocolContext);
}

/**
 * One read through the boundary. Keys are strings only (bigint is not serializable). The scenario is part of the key,
 * so fixture scenarios never share cached data.
 */
export function useRead<T>(key: readonly string[], read: (protocol: AssayProtocol) => Promise<T>) {
  const state = useProtocolState();
  const ready = state.status === "ready";
  return useQuery({
    queryKey: [ready ? (state.fixture?.scenario ?? "sdk") : "pending", ...key],
    queryFn: () => {
      if (!ready) throw new Error("Protocol not loaded");
      return read(state.protocol);
    },
    enabled: ready,
  });
}
