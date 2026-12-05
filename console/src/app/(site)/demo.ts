// Values measured on a local Anvil chain with contracts/script/DevStack.s.sol and its demo() entry point
// (docs/frontend/DEVSTACK.md section 5). Recorded from the GuardedSwapExecuted and ViolationDetected events of that
// run; not computed here. Not a public network, not protocol data from any live deployment.
export const devstackRun = {
  source: "Local Anvil chain, DevStack demonstration run",
  command: "forge script script/DevStack.s.sol --sig \"demo()\" --rpc-url http://127.0.0.1:8545 --broadcast --unlocked --sender <anvil account 0>",
  trade: "Exact input, 1 DEMA for DEMB",
  decimals: 18,
  hallmark: { version: 1, maxLpFeePips: 3000, maxExtraBps0to1: 30, maxExtraBps1to0: 30 },
  baseline: 996503243133298050n,
  bound: 993513733403898155n,
  steady: { label: "steady", feeBps: 10, amount: 995506739890164752n },
  bait: { label: "bait", feeBps: 75, amount: 989029468809798315n, pastBoundBps: 45 },
} as const;
