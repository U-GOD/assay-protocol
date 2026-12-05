// Example values for the landing figure. Not protocol data, and labeled as examples on the page.
// Computed with the D-003 bound for exact input: bound = floor(baseline * (10_000 - maxExtraBps) / 10_000),
// in 18-decimal base units: baseline 813427160000000000, maxExtraBps 30, bound 810986878520000000.
// Values below are truncated (not rounded) to 8 decimals. Hook A takes 10 bp of the baseline (delivers 812613732840000000); hook B takes 75 bp (807326456300000000).
export const heroExample = {
  trade: "Exact input, 2,500 USDC for WETH",
  hallmark: { version: 1, maxLpFeePips: 3000, maxExtraBps0to1: 30, maxExtraBps1to0: 30 },
  baseline: 0.81342716,
  bound: 0.81098687,
  hookA: 0.81261373,
  hookB: 0.80732645,
  hookBPastBoundBps: 45,
} as const;
