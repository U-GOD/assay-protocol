import { describe, expect, it } from "vitest";
import { dnsEncode, effectiveHallmark, replayHallmark, statusOf } from "../src/hooks.js";
import { permissionsOf } from "../src/index.js";

const hm = (version: number, bps: number) => ({ version, maxLpFeePips: 3000, maxExtraBps0to1: bps, maxExtraBps1to0: bps });
const none = { version: 0, maxLpFeePips: 0, maxExtraBps0to1: 0, maxExtraBps1to0: 0 };

describe("permissions", () => {
  it("decodes the DevStack hooks' flags (0x44)", () => {
    expect(permissionsOf("0xCc93eD6d693285EA9CF306d1Aa763F02e850c044")).toEqual({ flags: ["afterSwap", "afterSwapReturnDelta"], rejected: [] });
  });
  it("names the D-023 rejected bits", () => {
    expect(permissionsOf("0x000000000000000000000000000000000000000b").rejected).toEqual(["beforeSwapReturnDelta", "afterAddLiquidityReturnDelta", "afterRemoveLiquidityReturnDelta"]);
    expect(permissionsOf("0x0000000000000000000000000000000000003fff").flags).toHaveLength(14);
  });
});

describe("status", () => {
  it("maps the registry enum, with None as not registered", () => {
    expect([0, 1, 2, 3, 4, 5].map(statusOf)).toEqual([null, "registered", "active", "suspended", "revoked", null]);
  });
});

describe("hallmark in force", () => {
  const start = { active: hm(1, 30), pending: none, eta: 0n };
  it("takes a queued loosening exactly at its ETA, without an event", () => {
    const s = { active: hm(1, 30), pending: hm(2, 50), eta: 100n };
    expect(effectiveHallmark(s, 99n)).toEqual(hm(1, 30));
    expect(effectiveHallmark(s, 100n)).toEqual(hm(2, 50));
  });
  it("replays a tightening", () => {
    expect(effectiveHallmark(replayHallmark(start, [{ type: "activated", hallmark: hm(2, 20) }], 10n), 10n)).toEqual(hm(2, 20));
  });
  it("promotes a due loosening before queueing the next, as proposeHallmark does", () => {
    const due = { active: hm(1, 30), pending: hm(2, 50), eta: 5n };
    const s = replayHallmark(due, [{ type: "queued", hallmark: hm(3, 60), eta: 500n }], 10n);
    expect(s).toEqual({ active: hm(2, 50), pending: hm(3, 60), eta: 500n });
    expect(effectiveHallmark(s, 10n)).toEqual(hm(2, 50));
  });
  it("a tightening clears a pending loosening", () => {
    const s = replayHallmark({ active: hm(1, 30), pending: hm(2, 50), eta: 500n }, [{ type: "activated", hallmark: hm(3, 10) }], 10n);
    expect(s).toEqual({ active: hm(3, 10), pending: none, eta: 0n });
  });
});

describe("dnsEncode", () => {
  it("encodes a hook name in DNS wire format", () => {
    // 6 "steady" 5 "assay" 3 "eth" 0
    expect(dnsEncode("steady.assay.eth")).toBe("0x067374656164790561737361790365746800");
  });
  it("refuses labels outside [a-z0-9-] and empty labels", () => {
    expect(() => dnsEncode("Steady.assay.eth")).toThrow(RangeError);
    expect(() => dnsEncode("steady..eth")).toThrow(RangeError);
  });
});
