import { describe, expect, it, vi } from "vitest";
import { formatUnitsTruncated, groupDigits } from "@/components/format";
import { formatPips } from "@/components/HallmarkMark";
import { labelAnchor, scaleX } from "@/components/scale";
import { slugify } from "@/components/slug";
import { dataMode, loadProtocol } from "@/protocol";

describe("scaleX", () => {
  it("maps the domain onto the range", () => {
    expect(scaleX(0, [0, 10], [100, 200])).toBe(100);
    expect(scaleX(5, [0, 10], [100, 200])).toBe(150);
    expect(scaleX(10, [0, 10], [100, 200])).toBe(200);
  });
  it("clamps values outside the domain", () => {
    expect(scaleX(-1, [0, 10], [100, 200])).toBe(100);
    expect(scaleX(11, [0, 10], [100, 200])).toBe(200);
  });
  it("rejects a non-increasing domain", () => {
    expect(() => scaleX(1, [5, 5], [0, 1])).toThrow(RangeError);
  });
  it("anchors labels toward the inside of the plot", () => {
    expect(labelAnchor(10, [0, 100])).toBe("start");
    expect(labelAnchor(90, [0, 100])).toBe("end");
  });
});

describe("formatPips", () => {
  it("formats pips as a percentage without trailing zeros", () => {
    expect(formatPips(3000)).toBe("0.3%");
    expect(formatPips(500)).toBe("0.05%");
    expect(formatPips(1_000_000)).toBe("100%");
    expect(formatPips(1)).toBe("0.0001%");
  });
});

describe("slugify", () => {
  it("produces stable ASCII ids", () => {
    expect(slugify("What Assay does not do")).toBe("what-assay-does-not-do");
    expect(slugify("  Bonds, bounties & burn ")).toBe("bonds-bounties-burn");
  });
});

describe("data mode", () => {
  it("never selects a mode implicitly", () => {
    expect(dataMode(undefined)).toBe("none");
    expect(dataMode("live")).toBe("none");
    expect(dataMode("fixture")).toBe("fixture");
  });
  it("loads no protocol without an adapter, and the fixture adapter only in fixture mode", async () => {
    expect(await loadProtocol("none")).toBeNull();
    expect(await loadProtocol("sdk")).toBeNull(); // the SDK adapter registers in F7
    // Outside a fixture build the fixture branch is dead code, whatever mode is asked for.
    expect(await loadProtocol("fixture")).toBeNull();
    vi.stubEnv("NEXT_PUBLIC_ASSAY_DATA", "fixture");
    const loaded = await loadProtocol("fixture", "not-a-scenario");
    vi.unstubAllEnvs();
    expect(loaded?.fixture?.scenario).toBe("default");
  });
});


describe("formatUnitsTruncated", () => {
  it("truncates instead of rounding", () => {
    expect(formatUnitsTruncated(993513733403898155n, 18, 8)).toBe("0.99351373");
    expect(formatUnitsTruncated(999999999999999999n, 18, 8)).toBe("0.99999999");
  });
  it("handles whole numbers, padding and negatives", () => {
    expect(formatUnitsTruncated(1_000_000_000_000_000_000n, 18, 2)).toBe("1.00");
    expect(formatUnitsTruncated(5n, 18, 4)).toBe("0.0000");
    expect(formatUnitsTruncated(-1_500_000n, 6, 1)).toBe("-1.5");
    expect(formatUnitsTruncated(42n, 0, 3)).toBe("42");
  });
  it("rejects invalid precision", () => {
    expect(() => formatUnitsTruncated(1n, -1, 2)).toThrow(RangeError);
  });
});

describe("groupDigits", () => {
  it("groups in threes", () => {
    expect(groupDigits("996503243133298050")).toBe("996,503,243,133,298,050");
    expect(groupDigits("12")).toBe("12");
  });
});
