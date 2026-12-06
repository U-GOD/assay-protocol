import { describe, expect, it } from "vitest";
import { formatBlock, formatEth, formatUtc, isAddressFormat, shortAddress } from "@/components/format";
import { eventDetail, eventGroups, eventTitle } from "@/features/activity/events";
import { describeReadError, isRetryable } from "@/features/errors";
import { hookNotices } from "@/features/hooks/notices";
import { countByStatus, filterHooks, noFilter, sortHooks } from "@/features/hooks/select";
import type { Hallmark, ProtocolEvent } from "@/protocol/boundary";
import * as data from "@/protocol/fixtures/data";
import { createFixtureProtocol } from "@/protocol/fixtures";

const ETH = 10n ** 18n;
const byLabel = (label: string) => data.hooks.find((h) => h.label === label)!;

describe("formatting", () => {
  it("formats ETH truncated, without trailing zeros", () => {
    expect(formatEth(0n)).toBe("0 ETH");
    expect(formatEth(ETH)).toBe("1 ETH");
    expect(formatEth(ETH / 2n)).toBe("0.5 ETH");
    expect(formatEth(1234n * ETH + 99_999n * 10n ** 13n)).toBe("1,234.9999 ETH"); // truncated, not rounded to 1,235
  });
  it("shortens addresses and keeps the permission digits", () => {
    expect(shortAddress("0x0001000000000000000000000000000000002044")).toBe("0x0001…2044");
    expect(shortAddress("0x12")).toBe("0x12");
  });
  it("formats times in UTC and blocks with grouping", () => {
    expect(formatUtc(0n)).toBe("1970-01-01 00:00 UTC");
    expect(formatBlock(1234567n)).toBe("1,234,567");
  });
  it("checks address format only", () => {
    expect(isAddressFormat(data.hooks[0]!.hook)).toBe(true);
    expect(isAddressFormat("0x123")).toBe(false);
    expect(isAddressFormat("steady")).toBe(false);
  });
});

describe("hook selection", () => {
  it("filters on real fields", () => {
    expect(filterHooks(data.hooks, noFilter)).toHaveLength(8);
    expect(filterHooks(data.hooks, { ...noFilter, status: "revoked" }).map((h) => h.label).sort()).toEqual(["retired-example", "three-strikes"]);
    expect(filterHooks(data.hooks, { ...noFilter, guardableOnly: true }).every((h) => h.guardable)).toBe(true);
    expect(filterHooks(data.hooks, { ...noFilter, pendingOnly: true }).map((h) => h.label)).toEqual(["dynamic-fee"]);
  });
  it("sorts by name, strikes and bond, with name as the tie-breaker", () => {
    expect(sortHooks(data.hooks, { key: "name", descending: false })[0]!.label).toBe("awaiting-bond");
    expect(sortHooks(data.hooks, { key: "strikes", descending: true })[0]!.label).toBe("three-strikes");
    const byBond = sortHooks(data.hooks, { key: "bond", descending: true }).map((h) => h.label);
    expect(byBond[0]).toBe("dynamic-fee");
    expect(byBond.slice(1, 3)).toEqual(["code-changed", "flat-fee"]); // equal bonds, by name
  });
  it("counts by status", () => {
    expect(countByStatus(data.hooks)).toEqual([
      { status: "active", count: 4 },
      { status: "registered", count: 1 },
      { status: "suspended", count: 1 },
      { status: "revoked", count: 2 },
    ]);
  });
});

describe("hook state selection", () => {
  const titles = (label: string) => hookNotices(byLabel(label)).map((n) => n.title);
  it("explains every state the boundary can express", () => {
    expect(titles("flat-fee")).toEqual(["Guardable now"]);
    expect(titles("dynamic-fee")).toEqual(["Loosening queued"]);
    expect(titles("winding-down")).toEqual(["Unbonding"]);
    expect(titles("awaiting-bond")).toEqual(["Registered, not active"]);
    expect(titles("over-take")).toEqual(["Suspended after a recorded violation", "Bond frozen"]);
    expect(titles("code-changed")).toEqual(["Code changed since registration"]);
    expect(titles("retired-example")).toEqual(["Retired by its operator"]);
    expect(titles("three-strikes")).toEqual(["Revoked after three strikes"]);
  });
  it("states that settling is not available here, and uses no clock", () => {
    const frozen = hookNotices(byLabel("over-take")).find((n) => n.title === "Bond frozen")!;
    expect(frozen.text).toContain("Settling is not available in this application yet.");
    expect(frozen.text).toContain(formatUtc(byLabel("over-take").bond.settleableAt!));
  });
  it("reports an active hook whose bond does not count", () => {
    const h = { ...byLabel("flat-fee"), guardable: false, bondWei: 0n };
    expect(hookNotices(h).map((n) => n.title)).toEqual(["Bond does not count"]);
  });
});

describe("events", () => {
  it("puts every event type in exactly one filter group, and names each", () => {
    const types = Object.keys(eventTitle).sort();
    expect(eventGroups.flatMap((g) => g.types).sort()).toEqual(types);
  });
  it("describes violations with the measured margin", () => {
    const v = data.events.find((e) => e.type === "violation")!;
    expect(eventDetail(v)).toContain("39 bp past the bound");
    expect(eventDetail(v)).toContain("The swap was undone.");
  });
});

describe("read errors", () => {
  it("retries only what the SDK marks retryable", () => {
    expect(isRetryable({ kind: "rpc", message: "429", retryable: true })).toBe(true);
    expect(isRetryable({ kind: "rpc", message: "503", retryable: false })).toBe(false);
    expect(isRetryable(new Error("x"))).toBe(false);
    expect(describeReadError(new Error("x"))).toBe("Protocol data could not be read.");
  });
  it("says when the configured deployment is not on the chain, rather than showing an empty protocol", () => {
    const text = describeReadError({ kind: "deployment", reason: "missing-code", message: "No contract code at the router address." });
    expect(text).toMatch(/^The Assay contracts are not deployed at the configured addresses/);
    expect(text).toContain("No contract code at the router address.");
    expect(isRetryable({ kind: "deployment", reason: "wrong-chain", message: "x" })).toBe(false);
  });
});

describe("fixtures", () => {
  const floorBound = (b: bigint, bps: number) => (b * BigInt(10_000 - bps)) / 10_000n;
  const ceilBound = (b: bigint, bps: number) => (b * BigInt(10_000 + bps) + 9_999n) / 10_000n;

  it("label every object as fixture data", () => {
    const all = [data.network, data.totals, ...data.hooks, ...data.pools, ...data.events, ...data.reviews];
    expect(all.every((x) => x.source === "fixture")).toBe(true);
  });
  it("follow D-003 for every violation: the bound formula, and actual past the bound", () => {
    for (const e of data.events) {
      if (e.type !== "violation") continue;
      const m = e.measurement;
      const exactInput = m.bound <= m.baseline;
      expect(m.bound).toBe(exactInput ? floorBound(m.baseline, m.maxExtraBps) : ceilBound(m.baseline, m.maxExtraBps));
      expect(exactInput ? m.actual < m.bound : m.actual > m.bound).toBe(true);
      expect(m.marginBps).toBeLessThan(0);
    }
  });
  it("keep every guarded swap within the hallmark in force at its block", () => {
    const inForce = new Map<string, Hallmark>();
    for (const e of [...data.events].reverse()) {
      if (e.type === "hallmark-activated") inForce.set(e.hook!, e.hallmark);
      if (e.type !== "guarded-swap") continue;
      const h = inForce.get(e.hook!)!;
      expect(e.amountOut).toBeLessThanOrEqual(e.baseline);
      expect(e.amountOut).toBeGreaterThanOrEqual(floorBound(e.baseline, h.maxExtraBps0to1));
    }
  });
  it("give each violation the hallmark version in force", () => {
    const inForce = new Map<string, Hallmark>();
    for (const e of [...data.events].reverse()) {
      if (e.type === "hallmark-activated") inForce.set(e.hook!, e.hallmark);
      if (e.type === "violation") {
        expect(e.measurement.hallmarkVersion).toBe(inForce.get(e.hook!)!.version);
        expect(e.measurement.maxExtraBps).toBe(inForce.get(e.hook!)!.maxExtraBps0to1);
      }
    }
  });
  it("use hook addresses whose low bits match the listed permissions, with no rejected bits", () => {
    const bit: Record<string, number> = { beforeInitialize: 13, beforeSwap: 7, afterSwap: 6, afterSwapReturnDelta: 2 };
    for (const h of data.hooks) {
      const low = Number(BigInt(h.hook) & 0x3fffn);
      expect(low).toBe(h.permissions.flags.reduce((s, f) => s | (1 << bit[f]!), 0));
      expect(low & 0b1011).toBe(0);
    }
  });
  it("keep vault totals consistent with the bonds and events", () => {
    const sum = (f: (e: ProtocolEvent) => bigint) => data.events.reduce((s, e) => s + f(e), 0n);
    expect(data.totals.totalBondedWei).toBe(data.hooks.reduce((s, h) => s + h.bond.amountWei, 0n));
    expect(data.totals.burnedWei).toBe(sum((e) => (e.type === "settled" ? e.burnedWei : 0n)));
    expect(data.totals.totalClaimableWei).toBe(
      sum((e) => (e.type === "settled" ? e.bountyWei : 0n)) - sum((e) => (e.type === "claimed" ? e.amountWei : 0n)),
    );
  });
  it("give suspended and revoked hooks no hallmark, and count bonds only when guardable or unbonding", () => {
    for (const h of data.hooks) {
      if (h.status !== "active") expect(h.activeHallmark).toBeUndefined();
      if (h.bond.frozenAt !== undefined) expect(h.bondWei).toBe(0n);
    }
  });
});

describe("fixture scenarios", () => {
  it("serve the default data", async () => {
    const p = createFixtureProtocol("default");
    expect(await p.listHooks()).toHaveLength(8);
    expect((await p.getNetwork()).ens).toBe(false);
    expect(await p.getHook(data.hooks[0]!.hook.toUpperCase().replace("0X", "0x") as `0x${string}`)).not.toBeNull();
    expect(await p.listEvents({ limit: 3 })).toHaveLength(3);
  });
  it("serve names and canonical checks only with ENS", async () => {
    const p = createFixtureProtocol("ens");
    const h = await p.getHook(data.hooks[0]!.hook);
    expect(h?.name).toBe("flat-fee.assay-fixture.eth");
    expect(h?.canonical).toEqual({ checked: true, ok: true });
    expect((await p.listHooks())[0]).not.toHaveProperty("canonical");
  });
  it("serve an empty deployment, a failing network and a network without reviews", async () => {
    expect(await createFixtureProtocol("empty").listHooks()).toEqual([]);
    await expect(createFixtureProtocol("error").getNetwork()).rejects.toMatchObject({ kind: "rpc" });
    const nr = createFixtureProtocol("no-review-resolver");
    expect((await nr.getNetwork()).contracts.reviewResolver).toBeUndefined();
    expect(await nr.getReviews(data.hooks[0]!.hook)).toEqual([]);
  });
  it("never builds transactions", () => {
    expect(() => createFixtureProtocol().buildSettle(data.hooks[0]!.hook)).toThrow();
  });
});
