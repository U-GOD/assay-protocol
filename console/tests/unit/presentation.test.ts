import { describe, expect, it } from "vitest";
import { formatPips } from "@/components/HallmarkMark";
import { labelAnchor, scaleX } from "@/components/scale";
import { slugify } from "@/components/slug";
import { dataMode, getProtocol } from "@/protocol";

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
  it("reports no protocol when no adapter is registered", () => {
    expect(getProtocol("none")).toBeNull();
    expect(getProtocol("sdk")).toBeNull();
    expect(getProtocol("fixture")).toBeNull();
  });
});
