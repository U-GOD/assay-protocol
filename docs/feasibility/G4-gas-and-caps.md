# G4: Gas envelope and meter caps (milestone M2.4)

Date: 2026-12-04. Author: Claude Code. Result: pass. The D-018 caps (256 steps, 64 crossings) are validated.

This record covers the two parts of M2.4: equivalence of `CurveMeter` with the PoolManager deployed on Sepolia, and the worst-case gas of a guarded swap at the caps. All commands run from `contracts/`.

## 1. Deployed PoolManager equivalence

### Identity

| Check | Expected (docs/DEPLOYMENTS.md) | Observed |
|---|---|---|
| Chain | Sepolia, 11155111 | 11155111 |
| Address | `0xE03A1074c86CFeDd5C142C4F04F1a1536e203543` | same |
| Runtime code hash, block 12265490 | `0x0993...bce1` | `0x09930125a49f5b95caf8052991cc14d1240dca8b43f42b899115b86867e4bce1` |
| Runtime code hash, blocks 12269856 and 12270032 | same | same (24,009 bytes) |
| Nonzero storage among slots 0 to 3, block 12270032 | | slot 0 only (owner `0x5b73C5498c1E3b4dbA84de0F1833c4a029d90519`); `protocolFeeController()` is the zero address |

The pinned deployment is current. No discrepancy.

### Method

`test/fork/DeployedPoolManagerEquivalence.t.sol` runs the complete local meter suites (`CurveMeterDifferentialTest`, `CurveMeterBoundsTest`) with the deployed PoolManager in place of a locally built one (`test/fork/SepoliaPoolManager.sol`). Every test creates fresh tokens and pools, so the only deployed state used is the code and the owner slot. Ownership is transferred to the test contract inside the test only, so protocol fees can be set on the deployed code.

Two modes:

- Live fork, `SEPOLIA_RPC_URL=<url> SEPOLIA_FORK_BLOCK=<block> forge test --mp "test/fork/*"`.
- Deployed bytecode (default, offline), `forge test --mp "test/fork/*"`: the runtime code recorded at block 12270032 (`test/fork/data/sepolia-pool-manager.runtime.hex`) is placed at the deployed address with its owner slot, and its code hash is checked against the documented value before any test runs. Immutables are inside the runtime code and the address is the same, so `NoDelegateCall` behaves as deployed.

### Public RPC limitation

The public endpoint `https://ethereum-sepolia-rpc.publicnode.com` refuses state reads for blocks older than a few hundred blocks ("Archive requests require a personal token"). Consequences observed on 2026-12-04:

- The documented fork block 12265490 (about 4,400 blocks old) cannot be forked. Live runs used block 12269900.
- The bounds suite (11 tests) and two deterministic differential cases passed on the live fork at block 12269900.
- A 25-case campaign batch on the live fork ran for 19 minutes; by then the fork block had aged out of the endpoint's window, PoolManager storage reads returned HTTP 403, and the batch failed with an EVM revert caused by the database error. No comparison had failed before the RPC errors.

The full campaign was therefore run in deployed-bytecode mode. This is the same code, verified by hash; what it does not exercise is pre-existing on-chain pool state, which no test uses. An archive endpoint would allow the same campaign on a live fork, and is not needed for this result.

### Results (deployed bytecode)

| Suite | Result |
|---|---|
| Bounds (cap boundaries: exact cap succeeds, one less reverts; revert parity with the PoolManager for zero amount, uninitialized pool, price limits; caps never change a result, fuzz 256 runs) | 11 of 11 passed |
| Differential, default size (20 batches of 25, deterministic cases, negative controls, fuzz) | 36 of 36 passed |
| Differential campaign, `ASSAY_DIFF_CASES=500` (20 batches) | 20 of 20 passed |

Campaign totals (10,000 cases):

| Metric | Value |
|---|---|
| Swaps attempted | 24,877 |
| Compared (both succeeded) | 21,727 |
| Mismatches | 0 (largest absolute difference 0) |
| Both reverted | 3,150; reverted on only one side: 0 |
| Exact output | 6,267 compared |
| With protocol fee | 14,923 |
| Dynamic fee cases | 7,510 |
| Full fills / partial fills (price limit or liquidity) | 15,125 / 6,602 |
| Swaps crossing ticks / total crossings / largest | 6,448 / 24,193 / 59 |
| Largest step count | 6,944 |
| Positions added during cases (liquidity changes) | 80,269 |

The swap direction is chosen at random per case (`_runCase`). The deterministic cases cover exact input zero-for-one with tick crossings, exact output one-for-zero with crossings and a protocol fee, both price-limit and liquidity-exhaustion partial fills, dynamic fee overrides, and a start on an initialized tick. The three negative controls (wrong LP fee, protocol fee changed after the quote, liquidity changed after the quote) are each detected, so the comparison is not vacuous.

## 2. Worst-case gas at the caps

### What bounds the work

`CurveMeter.quote` reads PoolManager state only through `extsload`:

- once: `slot0` and `liquidity` (2 slots);
- every loop step: one tick-bitmap word (`_nextInitializedTickWithinOneWord`);
- every crossing: one `liquidityNet` slot.

So a capped quote reads at most `2 + maxSteps + maxCrossings` storage slots, 322 at the D-018 caps, and does a bounded amount of arithmetic per step (`TickMath`, `SwapMath.computeSwapStep`). The most expensive layout is one where every read is cold: each step enters a new bitmap word, and every crossed tick is the lowest tick of its word, so the crossing and the word boundary coincide and the next step reads a new cold word.

### Measurements

`test/router/AssayRouterWorstCaseGas.t.sol`, `forge test --mc AssayRouterWorstCaseGasTest -vv`. Local PoolManager built from the pinned v4-core (same code as deployed), tick spacing 1, static 0.3% fee, honest fee-only hook, router deployed with `maxSteps = 256`, `maxCrossings = 64`. Each measurement is the only call in its test, so all storage is cold. Swap amounts are found so that the quote uses exactly 256 steps (and 64 crossings where stated).

| Layout | Steps / crossings | Cold reads by the meter | Meter alone | Plain swap | Guarded swap | Guarded minus plain |
|---|---|---|---|---|---|---|
| STEPS, exact input | 256 / 0 | 258 | 1,709,704 | 1,564,408 | 2,813,758 | 1,249,350 |
| STEPS, exact output | same swap | | 1,667,907 | 1,507,746 | 2,704,536 | 1,196,790 |
| MIXED, exact input | 256 / 64 | 258 cold, 64 warm | 1,823,943 | 3,178,376 | 4,547,060 | 1,368,684 |
| MIXED, exact output | 256 / 64 | | 1,782,146 | 3,121,714 | 4,437,838 | 1,316,124 |
| EDGE (worst), exact input | 256 / 64 | 322 (all cold) | 1,947,527 | 3,301,960 | 4,666,228 | 1,364,268 |
| EDGE (worst), exact output | same swap | | 1,905,730 | | 4,557,006 | |

The cold-read counts were confirmed from call traces (`-vvvv`): every `extsload` in EDGE costs 2,378 gas (cold); MIXED has 258 cold and 64 warm reads.

One unit beyond the caps: twice the exact-cap input (more than 256 steps) reverts with `StepLimitExceeded(256)`, and a 33rd position inside the swapped range (more than 64 crossings) reverts with `CrossingLimitExceeded`; both are non-conforming and record nothing (`test_oneStepBeyondCap_aborts`, `test_oneCrossingBeyondCap_aborts`).

### Cost model

From the measurements, with F about 34.1k (call, two cold slots and the first two steps):

- a step that reads a cold bitmap word: S about 6.6k ((1,709,704 - 34,148) / 254 in STEPS);
- a crossing, on top of its step: C about 3.7k ((1,947,527 - 1,709,704) / 64, EDGE minus STEPS): one cold tick read plus the liquidity update;
- a step that re-reads a warm word costs about 2.0k less than S.

Meter gas is at most F + maxSteps x S + maxCrossings x C, about 34.1k + 256 x 6.6k + 64 x 3.7k = 1.95M at the caps, which EDGE reaches (1,947,527).

### Why the earlier per-step figures differ

`AssayRouterGasTest` reported about 8.2k per step for the 43-step, 40-crossing swap and about 6.6k for the 158-step swap. On tick spacing 60 one bitmap word spans 15,360 ticks, so the 43-step swap stays inside one word: its bitmap reads after the first are warm (378 gas each in the trace), and 40 of its 43 steps are crossings with a cold tick read (2,378 each). The model gives 34.1k + 41 x (6.6k - 2.0k + 3.7k), about 374k, against 372k measured. The 158-step swap on tick spacing 1 enters a new cold word at every step and crosses nothing: 34.1k + 156 x 6.6k, about 1.06M, against 1.059M. The per-step cost depends on the mix of cold words and crossings, not on the step count.

### Guarded swap total

The guarded swap costs the meter, the swap itself (whose pool reads are then warm, because the meter has read them), the hook, and a fixed router and registry cost of about 33.5k (small swap: 202,443 guarded minus 134,833 plain minus 34,148 meter; includes `guardView` at about 21.5k with the vault call, `unlock`, the self-call to `measuredHop` and settlement). The 256-byte returndata copy bound is unchanged.

At the caps, the guarded swap adds at most about 1.37M gas to the plain swap, and the largest guarded swap measured costs 4.67M. Recording a violation adds the registry and vault writes (measured in M2.5). Reference limits on 2026-12-04: the EIP-7825 per-transaction limit is 16,777,216; `eth_getBlockByNumber` reported a block gas limit of 200,000,000 on Sepolia and 60,000,000 on Ethereum mainnet. A worst-case guarded swap therefore uses about 28% of the per-transaction limit, leaving the remainder for the hook's own gas and the caller.

Not included: the gas a hook itself spends (the router forwards all remaining gas to the measured swap; a hook that exhausts it makes the swap non-conforming, see the G2 `GasBurnerHook` result), and native ETH pairs (unsupported in v1).

## 3. Conclusion

- `CurveMeter` matches the deployed Sepolia PoolManager exactly: 0 mismatches in 10,000 random cases, all deterministic cases, revert parity and cap boundaries. The deployment pinned in docs/DEPLOYMENTS.md is current.
- The meter's worst case at 256 steps and 64 crossings is 322 cold reads and about 1.95M gas; a worst-case guarded swap costs about 4.67M gas, well within the per-transaction limit.
- D-018 can be made final at 256 steps and 64 crossings. Lower caps are not needed for gas. Higher caps would allow longer swaps at about 6.6k gas per step and 3.7k per crossing.
