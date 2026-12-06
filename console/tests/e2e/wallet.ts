// A keyless test wallet for end-to-end tests: an EIP-1193 provider announced through EIP-6963. It holds no key; it
// forwards requests to a local Anvil, whose default accounts are unlocked. It refuses to send on any chain other
// than 31337, unless `forkChainId` names the chain of a local fork; even then it only ever talks to a loopback
// address, so nothing here can reach a public network.
import type { Page } from "@playwright/test";

export const ANVIL = "http://127.0.0.1:8545";
export const ACCOUNT = "0x70997970c51812dc3a010c7d01b50e0d17dc79c8"; // Anvil default account 1

export interface WalletOptions {
  /** The Anvil endpoint the wallet forwards to (default ANVIL). Must be a loopback address. */
  anvil?: string;
  /** The chain id of a local fork the wallet may also use, for example 11155111 for an Anvil fork of Sepolia. */
  forkChainId?: number;
  chainId?: number;
  rejectConnect?: boolean;
  rejectSend?: boolean;
  failSend?: boolean;
}

export async function installWallet(page: Page, options: WalletOptions = {}) {
  const endpoint = new URL(options.anvil ?? ANVIL);
  if (endpoint.hostname !== "127.0.0.1" && endpoint.hostname !== "localhost") throw new Error("The test wallet forwards only to a loopback address.");
  await page.addInitScript(
    ({ anvil, account, o }) => {
      let chainId = o.chainId ?? 31337;
      const local = (id: number) => id === 31337 || (o.forkChainId !== undefined && id === o.forkChainId);
      let connected = false;
      const listeners: Record<string, ((...a: unknown[]) => void)[]> = {};
      const emit = (event: string, value: unknown) => (listeners[event] ?? []).forEach((f) => f(value));
      const rpc = async (method: string, params: unknown) => {
        const res = await fetch(anvil, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) });
        const body = await res.json();
        if (body.error) throw Object.assign(new Error(body.error.message), { code: body.error.code });
        return body.result;
      };
      const reject = () => Object.assign(new Error("User rejected the request."), { code: 4001 });
      const provider = {
        async request({ method, params }: { method: string; params?: unknown[] }) {
          switch (method) {
            case "eth_chainId":
              return `0x${chainId.toString(16)}`;
            case "eth_accounts":
              return connected ? [account] : [];
            case "eth_requestAccounts":
              if (o.rejectConnect) throw reject();
              connected = true;
              return [account];
            case "wallet_requestPermissions":
            case "wallet_getPermissions":
              return [{ parentCapability: "eth_accounts" }];
            case "wallet_revokePermissions":
              connected = false;
              return null;
            case "wallet_switchEthereumChain": {
              chainId = parseInt((params![0] as { chainId: string }).chainId, 16);
              emit("chainChanged", `0x${chainId.toString(16)}`);
              return null;
            }
            case "eth_sendTransaction":
              if (o.rejectSend) throw reject();
              if (o.failSend) throw Object.assign(new Error("insufficient funds for gas"), { code: -32000 });
              if (!local(chainId)) throw new Error("The test wallet sends only on local Anvil.");
              return rpc(method, params);
            default:
              if (!local(chainId)) throw new Error("The test wallet reads only from local Anvil.");
              return rpc(method, params ?? []);
          }
        },
        on(event: string, f: (...a: unknown[]) => void) {
          (listeners[event] ??= []).push(f);
        },
        removeListener(event: string, f: (...a: unknown[]) => void) {
          listeners[event] = (listeners[event] ?? []).filter((x) => x !== f);
        },
      };
      const info = { uuid: "0f6c3f2e-0000-4000-8000-000000000001", name: "Test Wallet", icon: "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg'/%3E", rdns: "org.example.testwallet" };
      const announce = () => window.dispatchEvent(new CustomEvent("eip6963:announceProvider", { detail: Object.freeze({ info, provider }) }));
      // Lets a test move the wallet to another chain after connecting, as a user would in the wallet.
      (window as unknown as { testWallet: unknown }).testWallet = {
        setChain(id: number) {
          chainId = id;
          emit("chainChanged", `0x${id.toString(16)}`);
        },
      };
      window.addEventListener("eip6963:requestProvider", announce);
      announce();
    },
    { anvil: options.anvil ?? ANVIL, account: ACCOUNT, o: options },
  );
}
