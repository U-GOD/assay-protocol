// The SDK's ABIs against the compiled contracts: every error and event selector the SDK decodes must exist in
// `forge inspect` output, and every error the router can emit must be decodable. Uses the local build only.
import { execFileSync } from "node:child_process";
import { resolve } from "node:path";
import { toEventSelector, toFunctionSelector } from "viem";
import { describe, expect, it } from "vitest";
import { meterErrorsAbi, registryAbi, resolverAbi, routerAbi, vaultAbi } from "../../src/abi.js";

const contracts = resolve(import.meta.dirname, "../../../contracts");
const inspect = (name: string, what: "errors" | "events" | "methodIdentifiers") =>
  JSON.parse(execFileSync("forge", ["inspect", name, what, "--json"], { cwd: contracts, encoding: "utf8", maxBuffer: 16 * 1024 * 1024 })) as Record<string, string>;
type Item = { type: string; name: string; inputs: readonly { type: string }[] };
const sig = (x: Item) => `${x.name}(${x.inputs.map((i) => (i.type.startsWith("tuple") ? "tuple" : i.type)).join(",")})`;

describe("ABIs match the compiled contracts", () => {
  for (const [name, abi, extra] of [
    ["AssayRouter", routerAbi, meterErrorsAbi],
    ["AssayRegistry", registryAbi, []],
    ["BondVault", vaultAbi, []],
  ] as const) {
    it(name, () => {
      const strip = (s: string) => s.toLowerCase().replace(/^0x/, "");
      const errors = Object.values(inspect(name, "errors")).map(strip);
      const events = Object.values(inspect(name, "events")).map(strip);
      const methods = Object.values(inspect(name, "methodIdentifiers")).map((s) => `0x${s}`.toLowerCase());
      const all = [...abi, ...extra] as unknown as readonly Item[];
      const sdkErrors = all.filter((x) => x.type === "error").map((x) => toFunctionSelector(x as never).toLowerCase());
      for (const sel of sdkErrors) expect(errors, `error ${sel}`).toContain(sel.slice(2));
      for (const sel of errors) expect(sdkErrors, `contract error ${sel} not decodable`).toContain(`0x${sel}`);
      for (const ev of all.filter((x) => x.type === "event")) expect(events, sig(ev)).toContain(toEventSelector(ev as never).toLowerCase().slice(2));
      for (const fn of all.filter((x) => x.type === "function")) expect(methods, sig(fn)).toContain(toFunctionSelector(fn as never).toLowerCase());
    });
  }
  // The SDK calls one AssayResolver function (the canonical check for hook names) and decodes none of its errors.
  it("AssayResolver", () => {
    const methods = Object.values(inspect("AssayResolver", "methodIdentifiers")).map((s) => `0x${s}`.toLowerCase());
    for (const fn of (resolverAbi as unknown as readonly Item[]).filter((x) => x.type === "function")) expect(methods, sig(fn)).toContain(toFunctionSelector(fn as never).toLowerCase());
  });
});
