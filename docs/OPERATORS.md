# Operating a hook under Assay

This guide is for operators who register a Uniswap v4 hook with Assay. It states what the protocol guarantees an operator, what it does not, and what the operator must do in hook code. It reflects the contracts after the M2.6 remediation (`docs/reviews/M2.6-security-review.md`).

## 1. What a violation is

A violation is recorded against your hook only when a guarded swap through `AssayRouter` meets all of these conditions (D-011):

- your hook is Active, bonded, and its code hash matches the one registered;
- the pool's LP fee is dynamic, or static and at most your hallmark's `maxLpFeePips`;
- the hook-free baseline fully fills within the meter caps;
- the real swap returned normally and filled the specified amount exactly;
- the trader's actual cost is outside your declared envelope (D-003).

Hook reverts, out-of-gas, malformed return data, partial fills, cap overruns and pools with a static fee above your hallmark never record anything.

## 2. What Assay guarantees you

- Measurement noise cannot slash you: the baseline is bit-exact with the PoolManager (G1, G4), and only the router's own code can produce a violation result.
- A pool created by someone else with a static LP fee above your hallmark cannot slash you; such swaps are refused (`NonConforming(PoolFeeAboveHallmark)`).
- A dynamic LP fee can only be set by your hook (`PoolManager.updateDynamicLPFee` is restricted to the hook, and the initial dynamic fee is 0), so dynamic fees are your responsibility.

## 3. What Assay does not guarantee you

Assay measures what your hook actually does in the swap it is given. Your hook is responsible for its behavior in **every pool that uses it** and for **every input a trader can choose**. In particular:

- **Anyone can create a pool with your hook.** Uniswap v4 pool creation is permissionless. Unless your hook rejects pools in `beforeInitialize`, any currency pair, tick spacing, starting price and liquidity can be paired with it. The router measures each of those pools against your hallmark.
- **Traders control `hookData`.** The router passes it to your hook unchanged. If your hook charges fees, tips or rebates based on `hookData`, a trader can choose values that push the cost outside your envelope, report the violation, and earn the bounty while the swap is undone at no cost to them.
- **Traders can move any public state your hook reads** before calling the router: oracle prices, counters, per-block fee schedules, and state of other pools.
- **Hooks with public configuration functions** (for example a dynamic-fee setter callable by anyone) can be misconfigured by anyone.

## 4. Operator checklist

1. Restrict pools in `beforeInitialize` if your hook is not designed for arbitrary pools (for example, allow only listed currency pairs, fees and tick spacings).
2. Cap every input-dependent cost inside the hallmark: fees derived from `hookData`, oracles, volatility or time must be clamped in hook code to at most `maxLpFeePips` and `maxExtraBps` in each direction.
3. Do not expose configuration that changes swap cost to arbitrary callers.
4. Declare a hallmark that covers your worst case, not your typical case. Loosening takes two days; tightening is immediate.
5. Remember that your registration covers all pools using your hook address, including ones you did not create.

## 5. Bond rules

- Native ETH, at least `MIN_BOND` (0.05 ETH on testnets).
- Unbonding takes `UNBOND_DELAY` (3 days). **The bond keeps counting, and can still be frozen, until it becomes withdrawable.** Starting or cancelling unbonding changes nothing for traders or reporters (M2.6 F-03). At the moment the bond becomes withdrawable, the hook stops being guardable.
- A recorded violation freezes the whole bond. After `BOUNTY_DELAY` (1 day) anyone can settle it: 20% to the reporter, 80% burned (locked in the vault permanently). Self-reporting recovers at most the 20%.
- After a violation the hook is Suspended. After `REINSTATE_DELAY` (2 days) you can reinstate it, post a new bond and activate it again. The third strike revokes it permanently; its label is never reused.

## 6. Reporters

Any trader whose guarded swap meets the violation conditions is a reporter. A report names the bounty recipient explicitly (`GuardedSwap.reporter`, or the caller if zero). A copy of a report transaction sent by someone else still pays the named reporter, but nothing on chain stops another party from sending its own independent report first after seeing yours in the public mempool. Reporters who want to avoid that should submit through a private transaction service. A reporter that cannot receive ETH can claim to another address with `claimTo`.
