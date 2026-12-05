// Integration environment: a fresh local Anvil (chain 31337) on its own port, with the repository's contracts
// deployed by contracts/script/DevStack.s.sol, unchanged. Anvil's default accounts are unlocked by the node, so
// no private key appears anywhere. Nothing here can reach a public network: the script itself refuses any chain
// but 31337. Requires Foundry (forge, anvil) on the path.
import { type ChildProcess, execFile, spawn } from "node:child_process";
import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import type { TestProject } from "vitest/node";

const run = promisify(execFile);
const here = dirname(fileURLToPath(import.meta.url));
const contracts = resolve(here, "../../../contracts");
export const PORT = 8555;
const RPC = `http://127.0.0.1:${PORT}`;
const DEPLOYER = "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266"; // Anvil default account 0, local only

declare module "vitest" {
  export interface ProvidedContext {
    rpcUrl: string;
    manifest: unknown;
  }
}

async function waitForRpc(url: string, ms: number) {
  const until = Date.now() + ms;
  while (Date.now() < until) {
    try {
      const r = await fetch(url, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "eth_chainId", params: [] }) });
      if (r.ok) return;
    } catch {
      // not up yet
    }
    await new Promise((r) => setTimeout(r, 200));
  }
  throw new Error(`Anvil did not start on ${url}`);
}

export default async function setup(project: TestProject) {
  const anvil: ChildProcess = spawn("anvil", ["--host", "127.0.0.1", "--port", String(PORT), "--silent"], { stdio: "ignore" });
  try {
    await waitForRpc(RPC, 20_000);
    await run(
      "forge",
      ["script", "script/DevStack.s.sol", "--rpc-url", RPC, "--broadcast", "--unlocked", "--sender", DEPLOYER],
      { cwd: contracts, maxBuffer: 64 * 1024 * 1024, timeout: 900_000 },
    );
    const manifest = JSON.parse(readFileSync(resolve(contracts, "deployments/local.json"), "utf8"));
    if (manifest.chainId !== 31337) throw new Error("DevStack manifest is not for chain 31337");
    project.provide("rpcUrl", RPC);
    project.provide("manifest", manifest);
  } catch (e) {
    anvil.kill();
    throw e;
  }
  return () => {
    anvil.kill();
  };
}
