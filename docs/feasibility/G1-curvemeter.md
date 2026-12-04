# G1: CurveMeter baseline equivalence (feasibility record)

Status: **PASS WITH RESTRICTIONS** (2026-12-03). This is a historical evidence record. The production meter is specified in `docs/IMPLEMENTATION_PLAN.md` and decisions D-002, D-003 and D-005.

Archived spike sources and logs: `research/feasibility/g1/`. They are not part of the build.

## Question

Can a contract reproduce, from state readable through `extsload`, the exact token amounts the Uniswap v4 PoolManager returns for a hook-free swap, across exact input and output, both directions, many tick spacings and liquidity layouts, tick crossings, price limits, static and dynamic LP fees, and protocol fees?

## Environment

- forge 1.9.0 (commit 6056c58), solc 0.8.26, EVM cancun, `via_ir = true`, optimizer 200 runs.
- Uniswap v4-core `bea7f6d1c11cd5dc4f0d5151ffa37a1c239feee6`; forge-std `1de6eec`, solmate `4b47a19`, OpenZeppelin `dbb6104`.
- Local in-memory EVM (no fork). A fresh `PoolManager` deployed by v4-core's `Deployers` test utility.

## Method

What was compared: the exact `int128` pair (`amount0`, `amount1`) returned by `PoolManager.swap` to the caller, against the meter's computed pair on the same state. Equality required; tolerance zero.

Components:

- `CurveMeterSpike` (library): reads `slot0`, liquidity, tick-bitmap words and `liquidityNet` through `StateLibrary`, and repeats `Pool.swap`'s amount computation using v4-core's MIT libraries (`SwapMath`, `TickMath`, `SqrtPriceMath` via `SwapMath`, `LiquidityMath`, `BitMath`, `SafeCast`, `LPFeeLibrary`, `ProtocolFeeLibrary`). `TickBitmap.nextInitializedTickWithinOneWord` was ported to read bitmap words through `extsload`, because the original takes a storage mapping.
- `Executor`: `unlock` → `swap` → settle/take, returning the `BalanceDelta` from `swap` unchanged. `PoolSwapTest` was deliberately not used, because its extra `require` checks can revert independently of the swap.
- `FeeHook`: a hook with only `BEFORE_SWAP` permission that returns an optional LP fee override and no deltas, and can call `updateDynamicLPFee`. It exists only to exercise dynamic-fee paths; it does not change amounts beyond the fee.
- Each random case: random tick spacing (1, 10, 60, 200, 32767, or random 1 to 2000), fee mode (static; dynamic via override; dynamic via `slot0`; both), static fee (0, 100, 500, 3000, 10000, 1,000,000 or random), initial price anywhere in the tick range or near zero, on or between tick boundaries, optional protocol fee (0 to 1000 pips per direction), 0 to 6 positions or a dense mode of 20 to 40 narrow positions, then 1 to 4 consecutive swaps. Each swap is compared against the meter on the state immediately before it, so later swaps start from states produced by real swaps, including states exactly on tick boundaries.
- Swap parameters: random direction, exact output with probability 1/4, magnitude `2^k + r` with `k` up to 100, price limit at the extreme (60%), random valid (30%) or random possibly invalid (10%).

## Results

Final campaign: 20 batches of 5,000 deterministic seeds, run with `forge test --mt test_campaign_ -vv -j 4`. Wall time 24 min 43 s. All 20 batches passed.

| Metric | Value |
|---|---|
| Cases | 100,000 |
| Swaps attempted | 249,860 |
| Both succeeded, compared | 217,988 |
| Amount mismatches | **0** |
| Maximum absolute difference | **0 wei** |
| Both reverted | 31,872 |
| PoolManager reverted, meter did not | 0 |
| Meter reverted, PoolManager did not | 0 |
| Full fills | 150,624 (specified side equal to `amountSpecified` in every one) |
| Partial fills | 67,364 |
| Exact-output swaps attempted | 62,454 |
| Swaps with protocol fee | 150,620 |
| Dynamic-fee cases | 75,211 |
| Swaps crossing initialized ticks | 64,366 (231,428 crossings, maximum 65 in one swap) |
| Positions added / failed to add | 786,386 / 15,031 (failed positions were skipped) |
| Maximum loop steps in one swap | 6,944 |
| Swaps with more than 100 steps | 16,886 |
| Maximum meter gas in one swap | 52,052,548 |

Deterministic tests (all passed): exact-input zeroForOne with crossings; exact-output oneForZero with crossings and protocol fee; price-limit partial fill; liquidity-exhausted partial fill; dynamic override with protocol fee; swap starting on an initialized tick boundary after a swap ended there (`slot0.tick` = -121 at price of tick -120); 100% LP fee (exact input yields zero output, exact output reverts on both sides).

Negative controls (meter deliberately broken; each must be detected):

| Mutation | Detected as |
|---|---|
| Ignore protocol fee | 294 mismatches in 653 compared |
| Skip `liquidityNet` on crossing | 221 mismatches, 3 PoolManager-only reverts, 8 meter-only reverts |
| Wrong tick at a zeroForOne boundary | 137 meter-only reverts (runaway loop, out of gas) |

## Findings

1. The baseline is **bit-exact**. A tolerance of "1 wei per step", proposed before the experiment, is unnecessary and should not be used. Any difference is a real signal.
2. Trader amounts depend only on: `slot0` price, tick, protocol fee and LP fee (or the override), active liquidity, tick-bitmap words, `liquidityNet` of crossed initialized ticks, tick spacing, `amountSpecified` and the price limit. Fee growth and the LP/protocol fee split do not affect them.
3. `swapFee = protocolFee == 0 ? lpFee : protocolFee + lpFee - protocolFee * lpFee / 1_000_000` (v4-core `ProtocolFeeLibrary.calculateSwapFee`). Only the protocol fee controller can change the protocol fee (`ProtocolFees.sol` line 35).
4. **Bounded work is required.** In a 200-case smoke run with the meter call capped at 30M gas, 5 meter calls ran out of gas on swaps that walked many empty bitmap words. Re-run without the cap, the same 5 matched exactly. Worst observed cost was about 7.5k gas per loop step. A cap on initialized-tick crossings alone does not bound this; a cap on loop steps is needed (D-005).
5. A meter that runs out of gas or hits a cap is a measurement failure, not evidence about the hook. The harness kept these cases distinct (`meterOutOfGas` counter), and the protocol must as well (D-011).

## Harness effects and limitations

- The meter is a `view` call made immediately before the real swap in the same transaction; it cannot change state.
- The executor returns `swap`'s delta unchanged; settlement happens after `swap` returns and cannot alter the delta.
- Each case runs from a state snapshot and reverts afterwards (`vm.snapshotState` / `vm.revertToState`), so cases are independent.
- When both sides reverted, only the fact of reverting was compared, not the revert reason.
- Not covered: native ETH pairs; amounts above about 2^100; positions above 1/8 of the per-tick maximum liquidity; hooks that return deltas (outside the baseline definition; covered by router milestones).
- Executed against a locally deployed PoolManager built from the pinned commit, not against the deployed Sepolia PoolManager.

## Licensing

The meter loop is derived from `Pool.sol` (BUSL-1.1). See D-004.

## Reproduction

The archived harness expects to be placed in a Foundry project with v4-core at `lib/v4-core`:

```
cd <spike>/g1
forge test --mt "test_det_|test_control_|test_batch_smoke_unboundedGas" -vv
forge test --mt test_campaign_ -vv -j 4
```

The production differential suite (milestone M1.2) supersedes this harness.
