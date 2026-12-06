// The console's boundary must be the SDK's public types, unchanged (SDK_BOUNDARY.md section 3, version 2).
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { expect, it } from "vitest";

const body = (path: string) => {
  const lines = readFileSync(resolve(import.meta.dirname, path), "utf8").split("\n");
  let i = 0;
  while (lines[i]!.startsWith("//") || lines[i]!.trim() === "") i++;
  return lines.slice(i).join("\n");
};

it("console/src/protocol/boundary.ts equals sdk/src/types.ts below their headers", () => {
  expect(body("../../src/protocol/boundary.ts")).toBe(body("../../../sdk/src/types.ts"));
});
