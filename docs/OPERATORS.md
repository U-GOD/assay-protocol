# Operating a hook under Assay

This guide is for operators who register a Uniswap v4 hook with Assay. It states what the protocol guarantees an operator, what it does not, and what the operator must do in hook code. It reflects the contracts after the M2.6 remediation (`docs/reviews/M2.6-security-review.md`).

## 1. Which hooks can register

The hook address's low 14 bits are its Uniswap v4 permissions. `AssayRegistry.register` refuses an address carrying any of these, with `UnsupportedHookPermissions(rejectedFlags)` (D-023):

| Bit | Permission | Why |
|---|---|---|
| 3 | `beforeSwapReturnDelta` | Lets the hook price the swap itself (a custom curve). The baseline is the pool's own liquidity, which anyone can add to, so an honest custom curve could be framed (M2.6 finding N-01). |
| 1 | `afterAddLiquidityReturnDelta` | Liquidity accounting that v1 assurance does not need (fail-closed). |
| 0 | `afterRemoveLiquidityReturnDelta` | Same. |

Every other permission is supported, including `beforeSwap` (dynamic-fee overrides and pre-swap actions) and `afterSwapReturnDelta` (fee adjustments). A refused address cannot be registered, bonded, activated or slashed. The bits are fixed by the address, so choose them when you mine the hook address.

Three outcomes of a guarded swap must not be confused:

- **Unsupported hook:** refused at registration; it can never be guarded.
- **Non-conforming swap:** a failure (revert, out of gas, partial fill, caps, a static pool fee above the hallmark). The swap does not happen and nothing is recorded.
- **Violation:** a complete, clean measurement whose cost is outside your envelope. The only outcome that slashes.

## 2. What a violation is

A violation is recorded against your hook only when a guarded swap through `AssayRouter` meets all of these conditions (D-011):

- your hook is Active, bonded, and its code hash matches the one registered;
- the pool's LP fee is dynamic, or static and at most your hallmark's `maxLpFeePips`;
- the hook-free baseline fully fills within the meter caps;
- the real swap returned normally and filled the specified amount exactly;
- the trader's actual cost is outside your declared envelope (D-003).

Hook reverts, out-of-gas, malformed return data, partial fills, cap overruns and pools with a static fee above your hallmark never record anything.

## 3. What Assay guarantees you

- Measurement noise cannot slash you: the baseline is bit-exact with the PoolManager (G1, G4), and only the router's own code can produce a violation result.
- A pool created by someone else with a static LP fee above your hallmark cannot slash you; such swaps are refused (`NonConforming(PoolFeeAboveHallmark)`).
- A dynamic LP fee can only be set by your hook (`PoolManager.updateDynamicLPFee` is restricted to the hook, and the initial dynamic fee is 0), so dynamic fees are your responsibility.
- Liquidity added by others cannot frame a supported hook through the pool's pricing: without `beforeSwapReturnDelta`, the trader's full amount always goes through the pool, so the baseline and the actual swap see the same liquidity.

## 4. What Assay does not guarantee you

Assay measures what your hook actually does in the swap it is given. Your hook is responsible for its behavior in **every pool that uses it** and for **every input a trader can choose**. In particular:

- **Anyone can create a pool with your hook.** Uniswap v4 pool creation is permissionless. Unless your hook rejects pools in `beforeInitialize`, any currency pair, tick spacing, starting price and liquidity can be paired with it. The router measures each of those pools against your hallmark.
- **Traders control `hookData`.** The router passes it to your hook unchanged. If your hook charges fees, tips or rebates based on `hookData`, a trader can choose values that push the cost outside your envelope, report the violation, and earn the bounty while the swap is undone at no cost to them.
- **Traders can move any public state your hook reads** before calling the router: oracle prices, counters, per-block fee schedules, and state of other pools.
- **Hooks with public configuration functions** (for example a dynamic-fee setter callable by anyone) can be misconfigured by anyone.
- **Actions your hook takes before the swap (T-01).** The baseline is computed before `beforeSwap` runs. If your `beforeSwap` moves the pool against the trader (swapping in the same direction, removing liquidity, executing orders that others placed, as a TWAMM-style hook would), the trader's result can fall below the baseline, and anyone who can trigger that action can cause a violation. Do not move the pool against the trader in `beforeSwap` on input others control; run such orders in `afterSwap`, after the trader's swap, instead.

## 5. Operator checklist

1. Restrict pools in `beforeInitialize` if your hook is not designed for arbitrary pools (for example, allow only listed currency pairs, fees and tick spacings).
2. Cap every input-dependent cost inside the hallmark: fees derived from `hookData`, oracles, volatility or time must be clamped in hook code to at most `maxLpFeePips` and `maxExtraBps` in each direction. For an `afterSwap` adjustment, take at most `maxExtraBps` of the pool's own delta (the `delta` argument of `afterSwap`), rounded down; that bound can never be exceeded whatever liquidity others add.
3. Do not move the pool against the trader in `beforeSwap` on input others control (T-01).
4. Do not expose configuration that changes swap cost to arbitrary callers.
5. Declare a hallmark that covers your worst case, not your typical case. Loosening takes two days; tightening is immediate.
6. Remember that your registration covers all pools using your hook address, including ones you did not create.

## 6. Bond rules

- Native ETH, at least `MIN_BOND` (0.05 ETH on testnets).
- Unbonding takes `UNBOND_DELAY` (3 days). **The bond keeps counting, and can still be frozen, until it becomes withdrawable.** Starting or cancelling unbonding changes nothing for traders or reporters (M2.6 F-03). At the moment the bond becomes withdrawable, the hook stops being guardable.
- A recorded violation freezes the whole bond. After `BOUNTY_DELAY` (1 day) anyone can settle it: 20% to the reporter, 80% burned (locked in the vault permanently). Self-reporting recovers at most the 20%.
- After a violation the hook is Suspended. After `REINSTATE_DELAY` (2 days) you can reinstate it, post a new bond and activate it again. The third strike revokes it permanently; its label is never reused.

## 7. Reporters

Any trader whose guarded swap meets the violation conditions is a reporter. A report names the bounty recipient (`GuardedSwap.reporter`, or the caller if zero). The field is not authenticated: only a byte-for-byte replay of your transaction still pays you. Anyone who sees your report pending can send the same swap naming itself, at no token cost, and the first report recorded wins. Private transaction submission reduces exposure to the public mempool but does not guarantee the bounty: it depends on the relay, and someone else may find the same violation independently. A reporter that cannot receive ETH can claim to another address with `claimTo`; a reporter address that can call neither `claim` nor `claimTo` leaves its bounty locked in the vault.

## 8. Your hook's name

- Registration binds one label to one hook forever: `<label>.<parent>.eth` always resolves to that hook, in every status, and the label is never reused after revocation or retirement.
- Every `assay.` record is computed from the registry and the vault when read. Nobody, including you, can set or override one.
- You may set a records resolver (`setRecordsResolver`) for your own records, such as agent records. Only keys that do not start with `assay.` are forwarded to it. Each lookup gets 300,000 gas and at most 4,096 bytes of return data, and must return a valid string; otherwise the record reads as empty.
- Reviews (`assay.review.<id>`) come from the shared review resolver, and only from a record written on your hook's own name. A review is attached to the name, not to your hook's code: reviewers should name the hook address or code hash in the value, and clients should compare it with `assay.hook` and `assay.codehash`.
- Clients are told to check the name with `AssayResolver.canonicalHook` and to act on `assay.guardable`. Keep your bond counting and your hook Active if you want guarded swaps.
