# Architectural decision record

Accepted decisions are binding on every agent (see `AGENTS.md` section 1). To change one, add a new entry with status `Proposed` that references the old one; only the architecture owner (Claude Code or the human maintainer) moves it to `Accepted` or `Rejected`. Never edit the substance of an accepted entry; supersede it.

Entry format: ID, title, status, date, context, decision, consequences, evidence.

---

## D-001: v1 execution scope

- Status: Accepted, 2026-12-04
- Context: The feasibility assessment concluded Assay is viable only in a narrowed form.
- Decision: v1 supports guarded **single-hop** swaps on Uniswap v4 pools whose currencies are both standard ERC-20 tokens, through `AssayRouter` only. Excluded: native ETH pairs, fee-on-transfer and rebasing tokens, multi-hop routes, and any protection for execution paths other than `AssayRouter`.
- Consequences: Hooks remain free to behave differently toward other routers. Documentation must say so.
- Evidence: `docs/feasibility/G1-curvemeter.md`, `docs/feasibility/G3-ensv2.md`.

- Amended 2026-12-04: the original text excluded custom-curve and aggregator hooks on the assumption that they fail the full-fill rule. The G2 suite showed that a custom curve that fully fills is measured against the pool's concentrated-liquidity baseline like any other hook (it executes within the envelope and is a violation outside it). Pools whose concentrated liquidity cannot fill the swap are non-conforming because the baseline itself is a partial fill.
- Amended 2026-12-05: the previous amendment is superseded for custom curves by D-023. M2.6 review finding N-01 showed that a third party can add liquidity to move the baseline of a hook that prices from its own reserves, so custom-curve hooks (beforeSwapReturnDelta) cannot be registered in v1.

## D-002: Baseline definition

- Status: Accepted, 2026-12-04
- Decision: The baseline is the Uniswap v4 PoolManager concentrated-liquidity swap computation (`Pool.swap` amount logic) evaluated on pool state read at the start of the measured hop, with `lpFee` equal to the hallmark's declared `maxLpFeePips`, the protocol fee read from the pool's `slot0`, and the trader's `amountSpecified` and `sqrtPriceLimitX96`. State read: `slot0` (price, tick, protocol fee), active liquidity, tick-bitmap words, and `liquidityNet` of each crossed initialized tick, all through `extsload`.
- Consequences: Fee growth and the protocol/LP fee split do not affect trader amounts and are not read. Exactness holds for the hook-free curve; the baseline makes no claim about what a hook "should" do beyond its declaration.
- Evidence: G1 campaign, 217,988 compared swaps, 0 mismatches, maximum difference 0 wei.

## D-003: Cost envelope metric

- Status: Accepted, 2026-12-04
- Decision: With a full fill, the trader's specified-side amount equals `amountSpecified` exactly (verified on 150,624 full fills), so all hook effects land on the unspecified side. The enforced bound is:
  - exact input: `actualOut >= floor(baselineOut * (10_000 - maxExtraBps) / 10_000)`
  - exact output: `actualIn <= ceil(baselineIn * (10_000 + maxExtraBps) / 10_000)`
  where `maxExtraBps` is the hallmark value for the swap direction. Tolerance is zero beyond this rounding (rounding favors the hook by at most one unit, which can never create a false violation).
- Consequences: Dynamic LP fees and hook-returned deltas are not distinguished; the bound is on total trader cost. The actual fee charged is available from the PoolManager `Swap` event for reporting.

## D-004: CurveMeter licensing

- Status: Accepted, 2026-12-04
- Context: The meter's swap loop is derived from v4-core `src/libraries/Pool.sol`, licensed BUSL-1.1 with a Change Date of the earlier of 2027-06-15 or a date specified by the licensor, after which it converts to MIT. BUSL permits non-production use.
- Decision: `contracts/src/meter/CurveMeter.sol` is licensed BUSL-1.1 and carries a header explaining the derivation. Deployments before the Change Date are testnet only. A mainnet deployment before then requires either a clean-room reimplementation with its own differential evidence or written confirmation from the licensor.
- Consequences: The repository is MIT except this file. The README states this.

## D-005: Bounded meter computation

- Status: Accepted, 2026-12-04
- Context: In G1, five swaps that traversed many empty tick-bitmap words exceeded a 30M gas cap inside the meter (about 7.5k gas per loop step through `extsload`). With the cap removed they matched exactly. Limiting initialized-tick crossings alone does not bound work.
- Decision: `CurveMeter.quote` requires two non-zero caps, `maxSteps` (loop iterations, including steps that cross no initialized tick) and `maxCrossings` (initialized ticks crossed). Exceeding either reverts with a dedicated error. The router treats meter reverts, partial baseline fills, and out-of-gas conditions as **non-conforming**: the swap does not execute and nothing is recorded against the hook.
- Consequences: Very large swaps or swaps toward extreme prices may be unsupported. Values for the caps are set by milestone M2.4 (gas characterization); until then tests pass explicit caps.

## D-006: ENS integration architecture

- Status: Accepted, 2026-12-04 (revisit only if a concrete need for tokenized hook names appears)
- Decision: `AssayRegistry` implements the ENSv2 `IRegistry` read interface (`getSubregistry`, `getResolver`, `getParent`) directly and is the subregistry of the Assay parent `.eth` name. It does not subclass `PermissionedRegistry`, and hook names are not ERC-1155 tokens. `AssayResolver` is an ENSIP-10 extended resolver that computes all `assay.*` records from registry state. Assay uses minimal local interfaces for ENS contracts, verified against the live Sepolia deployment pinned in `docs/DEPLOYMENTS.md`; it does not import the ENS contracts repository.
- Consequences: The Universal Resolver only calls `getResolver` and `getSubregistry` on a registry (verified in source and on a Sepolia fork), so resolution works. `findExactOwner` does not apply to hook names.
- Evidence: G3 fork tests, 6 of 6 passing.

## D-007: Suspension is an explicit status, never a null resolver

- Status: Accepted, 2026-12-04
- Context: G3 showed that if a suspended hook name's resolver is set to zero, the Universal Resolver falls back to the nearest ancestor resolver, which in the test served a stale `active` record.
- Decision: A registered hook label always resolves to `AssayResolver`. Suspension and revocation are expressed as `assay.status` = `suspended` / `revoked` with the hallmark withheld (`assay.hallmark` empty, `data(assay.hallmark)` empty). The parent name's resolver is also `AssayResolver`, and it returns no Assay records for unregistered or deeper names.
- Consequences: "Fail closed" means Assay-aware clients that check status refuse the hook. It does not disable the hook anywhere else.

## D-008: Critical path reads the registry directly

- Status: Accepted, 2026-12-04
- Decision: `AssayRouter` reads status, active hallmark and pinned code hash from `AssayRegistry` storage through one view call keyed by hook address. The Universal Resolver is used for discovery and publication only.
- Evidence: on the fork, the registry read cost about 16.3k gas versus about 114.7k for one Universal Resolver text lookup (both warm).

## D-009: Ownership of the Assay parent name

- Status: Accepted, 2026-12-04
- Decision: The parent `.eth` name is registered with `AssayRegistry` as its owner, so no externally owned account can change its subregistry or resolver. `AssayRegistry` implements `onERC1155Received`.
- Open: renewal. The live `ETHRegistrar` source at `0f10caf` shows no public renewal function, and the renewal path for a contract-held name is unverified (STATUS open question Q-002). The registration duration and renewal design must be resolved before the live Sepolia deployment.
- Resolved 2026-12-05 by D-025: the registrar's `renew` (in `AbstractETHRegistrar` at `0f10caf`) is public and permissionless; the earlier reading missed the base contract.

## D-010: Hook binding and code identity

- Status: Accepted, 2026-12-04
- Decision: A hook may be registered only by a "namer" of the hook, using the same rule as ENSv2 `AccountNamerLib.isNamer`: the hook address itself, its `Ownable.owner()`, or an address for which `IContractNamer.isContractNamer` returns true. One hook maps to one label and one label to one hook. The registering address becomes the operator permanently; later changes to the hook's `Ownable` owner do not move accountability. The hook's runtime code hash is pinned at registration and checked by the router on every guarded swap.
- Open: detection of proxies and `DELEGATECALL`-based hooks at registration (STATUS Q-003). Until resolved, the code-hash pin is the only code-identity control, and proxies are documented as unsupported.

## D-011: Slashing requires a clean, complete measurement

- Status: Accepted, 2026-12-04
- Decision: A violation is recorded only when all of the following hold: single hop; hook status Active (so its address passed the registration permission check, D-023); code hash matches; the pool's LP fee is dynamic or a static fee at most the hallmark's maximum (D-020); baseline computed within caps with a full fill; the real swap returned normally with a full fill on the specified side; the envelope check in D-003 failed. Every other failure mode (hook revert, out of gas, cap exceeded, partial fill, unexpected state) aborts the swap without recording anything.
- Consequences: The router never interprets revert data from the hook or the PoolManager as evidence. Only the router's own measured frame can produce a violation result.

## D-012: Bond semantics

- Status: Accepted, 2026-12-04
- Decision: The bond is a deterrent and bounty source, not insurance. Measured violations are reverted, so guarded traders lose nothing that needs compensation. On a recorded violation the whole bond is frozen; the reporter's bounty is capped (a fixed fraction of the bond, parameter set in M3.1); the remainder is burned, never paid to the protocol or returned to the operator. Unbonding requires a delay at least as long as the hallmark loosening timelock.
- Consequences: Self-reporting by an operator can recover at most the bounty cap.

## D-013: Reverse naming is optional

- Status: Accepted, 2026-12-04
- Decision: Canonical binding is the registry's own hook-to-label mapping plus the client check in the resolver specification. Setting a hook's ENS primary name through the live reverse adapters is optional and for display. G3 showed the round trip works with the live adapters.

## D-014: One file per commit

- Status: Accepted, 2026-12-04
- Decision: Every commit changes exactly one file. See `AGENTS.md` section 14.

## D-015: Repository layout and toolchain

- Status: Accepted, 2026-12-04
- Decision: The Foundry project lives in `contracts/` with its own `foundry.toml`. Solidity 0.8.26, EVM cancun, `via_ir = true`. Uniswap `v4-core` is a git submodule at `contracts/lib/v4-core`, pinned to `bea7f6d1c11cd5dc4f0d5151ffa37a1c239feee6` (the commit G1 was validated against). forge-std, solmate and OpenZeppelin are taken from v4-core's nested submodules through remappings.

## D-016: Hallmark change rules

- Status: Accepted, 2026-12-04
- Decision: A proposed hallmark is a tightening if and only if every enforced field is less than or equal to the active value; it then applies immediately. Any other change, including a mixed change, is a loosening and becomes active only after `HALLMARK_TIMELOCK`. Promotion of a matured pending hallmark is lazy: `activeHallmark(hook)` returns the pending value once its activation time has passed, so the active hallmark at any block is deterministic. Proposing a loosening while another is pending replaces it and restarts the timelock. A tightening applies immediately and cancels any pending loosening.
- Evidence: G3 `test_permissions_and_timelock`.

## D-017: Bond asset and payout style

- Status: Accepted, 2026-12-04
- Context: Bonds need one asset whose transfer behavior is fully known. Paying bounties in each reporter's ENSIP-31 preferred asset would add swaps and token risk to the violation path.
- Decision: `BondVault` holds bonds in native ETH. All outgoing value transfers (bounty claims, withdrawals after unbonding) are pull-based and protected by a reentrancy guard. The violation path itself transfers no value.
- Consequences: Bounties are paid in ETH. Converting to a preferred asset is left to agents off-chain.

## D-018: Meter cap values

- Status: Accepted provisionally by the maintainer, 2026-12-04; final on 2026-12-04 after M2.4 (`docs/feasibility/G4-gas-and-caps.md`): the meter matched the deployed Sepolia PoolManager in 10,000 cases with no mismatch, and the worst case at the caps was measured.
- Context: `AssayRouterGasTest` (cold reads, one measured call per test) measured: small swap (2 steps) 134.8k plain versus 202.4k guarded (+67.6k); 43 steps and 40 crossings 1.373M versus 1.702M (+329k); 158 steps and no crossings 1.010M versus 1.799M (+789k). The meter alone costs about 34k for 2 steps and about 6.7k per additional step with cold reads; a crossing adds one `liquidityNet` read. In the G1 campaign, swaps on tick spacing 60 or more needed few steps; step counts in the thousands came only from tick spacing 1 to 10 combined with price moves across most of the tick range.
- Decision: `maxSteps = 256` and `maxCrossings = 64`, passed to the `AssayRouter` constructor. 256 steps let a tick-spacing-1 swap move about 65,000 ticks. A capped quote reads at most 2 + 256 + 64 = 322 storage slots. Measured worst case (every read cold): meter 1,947,527 gas; guarded swap 4,666,228 gas, of which 1,364,268 is added to the plain swap; about 28% of the EIP-7825 per-transaction limit of 16,777,216. (The earlier estimate of 64 x 2.6k per crossing was low; a crossing costs about 3.7k on top of its step.)
- Consequences: Swaps above either cap are non-conforming and abort with `StepLimitExceeded` or `CrossingLimitExceeded`; nothing is recorded. Integrators should split such swaps. The values are constructor arguments, so a deployment can choose others without code changes.

## D-019: Hook labels are first come, first served

- Status: Accepted, 2026-12-04 (maintainer decision on Q-011).
- Context: Any namer of a hook can claim any free label, including labels that resemble well-known projects.
- Decision: No reservation mechanism. A label is not proof of affiliation or authenticity. A hook's identity is the full ENS name together with the registered hook address (the canonical check in `docs/IMPLEMENTATION_PLAN.md` section 2.6).
- Consequences: Documentation, the SDK and any user interface must say that a label alone proves nothing, and must display the hook address and canonical-check result next to the name.

## D-020: Pool scope of the guarantee

- Status: Accepted, 2026-12-04 (maintainer approval of the M2.6 remediation, findings F-01 and F-02).
- Context: Uniswap v4 pool creation is permissionless, so any pool can use a registered hook, and traders choose `hookData`. The router measured every such pool against the hallmark, so anyone could slash an honest hook through a pool with a static LP fee above the hallmark.
- Decision: The router refuses a pool whose LP fee is static and above `maxLpFeePips` as non-conforming (`PoolFeeAboveHallmark`); nothing is recorded. Dynamic-fee pools stay measured, because only the hook can set their fee. The guarantee is stated as: a hook is never slashed for measurement noise, its own reverts or gas use, partial fills, or a static pool fee above its hallmark; it remains responsible for its behavior in every pool that uses it and for every `hookData` (`docs/OPERATORS.md`).
- Consequences: Operators must restrict unsupported pools in `beforeInitialize` and cap input-dependent costs. A cheating hook in a pool whose static fee exceeds its hallmark cannot be measured there; guarded traders are refused, not harmed.

## D-021: An unbonding bond counts until it is withdrawable

- Status: Accepted, 2026-12-04 (M2.6 finding F-03).
- Context: An unbonding bond stopped counting at once, so an operator could front-run a report with `beginUnbond` and restore the hook with `cancelUnbond`.
- Decision: `isBonded` is true while the bond is at least `MIN_BOND`, not frozen, and not withdrawable (`block.timestamp < unbondingAt + UNBOND_DELAY`). The guard and `withdraw` share the same boundary.
- Consequences: A bond stays at risk for the full `UNBOND_DELAY` after `beginUnbond`, as D-012 intended. A hook can be activated while its bond is unbonding; it stops being guardable when the bond becomes withdrawable. No new economic parameter.

## D-022: Explicit bounty recipient

- Status: Accepted, 2026-12-04 (M2.6 finding F-05).
- Context: The bounty went to `msg.sender`, so contract callers might be unable to claim, and anyone resending a report took its bounty.
- Decision: `GuardedSwap.reporter` names the bounty recipient (zero means the caller); `BondVault.claimTo(to)` lets a reporter be paid at another address. Bounty size and timing are unchanged.
- Consequences: The `reporter` field is not authenticated; it only binds a byte-for-byte replay of the transaction. Anyone who sees a pending report can send the same swap with its own address in `reporter` (it needs no tokens, because the violation path settles nothing), and the first report recorded wins. No on-chain mechanism prevents that, because the violation is reproducible by anyone from public state (commit-reveal does not help: standing commitments can be kept for every active hook). Private transaction submission reduces exposure to the public mempool but guarantees nothing: it depends on the relay, and anyone may find the same violation independently. Bounties are first come, first served (M2.6 remediation review N-02).

## D-023: v1 hook permission scope

- Status: Accepted, 2026-12-05 (maintainer approval of decisions A, B and C in `docs/reviews/M2.6-N01-permission-analysis.md`; M2.6 remediation review finding N-01).
- Context: A hook that prices swaps from its own reserves through beforeSwapReturnDelta replaces the pool's pricing, while the baseline is the pool's own concentrated-liquidity result. Anyone can add liquidity to any pool, so a third party can raise the baseline above an honest custom curve's quote and slash it, even in the operator's own pool. No hook design avoids this: a custom curve that refuses all pool liquidity makes every guarded swap non-conforming.
- Decision: `AssayRegistry.register` rejects any hook address carrying Uniswap v4 permission bit 3 (beforeSwapReturnDelta), bit 1 (afterAddLiquidityReturnDelta) or bit 0 (afterRemoveLiquidityReturnDelta), with `UnsupportedHookPermissions(rejectedFlags)`, before writing any state. The PoolManager reads permissions only from these address bits, so they cannot change after deployment. All other permissions stay supported, in particular afterSwapReturnDelta (fee adjustments, the mechanism `maxExtraBps` describes; decision A) and beforeSwap without a return delta (dynamic-fee overrides and pre-swap actions; decision B). Bits 1 and 0 are never called in a guarded swap and are rejected only to fail closed (decision C).
- Consequences: Custom-curve hooks receive no slashable assurance in v1. Without bit 3 the PoolManager always swaps the trader's full amount through the pool, so a hook can change the trader's result only through its LP fee, its own pre-swap actions (beforeSwap), or an afterSwap adjustment it chooses after seeing the pool's result. Operators of beforeSwap hooks are responsible for any pre-swap action that third parties can trigger (T-01). Supersedes the 2026-12-04 amendment to D-001 for custom curves.

## D-024: AssayResolver records, forwarding and canonical check

- Status: Accepted, 2026-12-05 (M3.1; implementation detail within D-006, D-007 and section 5.5, no change to them)
- Context: Section 5.5 fixed the record set. Implementation needed: how the resolver finds the parent, how retired and violation-revoked hooks are told apart without a new registry status, how a client sees that a hook marked `active` is not actually guardable (bond withdrawable, code changed), how forwarding to operator-chosen contracts stays safe, and how a contract can check that a name is canonical without off-chain tooling.
- Decision:
  - `AssayResolver(registry, reviewResolver)` has no owner, no setter and no storage besides two immutables. Every record is computed from `AssayRegistry` and `BondVault` at read time; the parent name is `registry.parentLabel()` + `.eth`.
  - Status vocabulary is unchanged (`registered`, `active`, `suspended`, `revoked`). Retirement stays `revoked` (D-007, section 3.6). A new key `assay.revocation` is `retired` or `violations` for a revoked hook (strikes below or at `MAX_STRIKES`), empty otherwise.
  - A new key `assay.guardable` is `true` exactly when the router's own precondition holds: status Active, code hash matches, bond counts (`guardView`). `assay.bond` is the bond amount while it counts, else `0`. `assay.pending` is published only while Active, like `assay.hallmark`.
  - Forwarding: text keys starting with `assay.`, compared case-insensitively, are never forwarded. `assay.review.<id>` (exact lowercase, non-empty id) goes only to the review resolver. Other text keys go to the hook's `recordsResolver`: ENSIP-10 `resolve` first, then `text(node, key)`. Each call is a static call with 100,000 gas, accepts at most 4,096 return bytes, and must be a valid ABI encoding of one string; any failure is an empty value. Forwarding happens only for exact bound hook names.
  - Unknown record types revert `UnsupportedSelector` (fail closed). A malformed DNS name reverts `InvalidName`; a node that is not the name's namehash reverts `NodeMismatch`.
  - `canonicalHook(name)` returns the hook and status only if `name` is exactly `<label>.<parent>.eth`, the label is bound, the registry is wired to this resolver, and the live `.eth` registry currently routes the parent label to this registry and this resolver. Otherwise zero and `None`.
- Consequences: Clients identify a hook by `canonicalHook` (or the `UniversalHelper.findParentRegistry` check in section 2.6) and decide on `assay.guardable`, not on `assay.status` alone. Operator-controlled contracts can affect only non-`assay.` keys. On a Sepolia fork, an expired parent name stops resolving every hook name, and after a grace period of about 28 days anyone can register the label again and serve forged records under the same names; both canonical checks reject them, but clients that skip the check do not (Q-002, M3.4: renewal must be settled before deployment).
- Amendment (2026-12-05, M3 review `docs/reviews/M3-resolver-review.md`): the constructor is `AssayResolver(registry, rootRegistry, reviewResolver)`. `canonicalHook` additionally requires that the ENS root still routes `eth` to the registry's `.eth` registry (R-02) and that `AssayRegistry` owns the parent token (R-01); any revert from an ENS registry counts as not canonical.
- Amendment (2026-12-05, independent review `docs/reviews/M3-independent-review.md`):
  - `canonicalHook` also requires `AssayRegistry` to be the only holder of the parent token's set-subregistry and set-resolver roles and their admin roles (IR-05), and treats a malformed ENS answer like a revert (IR-04).
  - `assay.review.<id>` is forwarded only if the name has its own record in the review resolver (`getRecordId(node) != 0`); the review resolver's default record is never served (IR-02). A review is attached to a name, not to a hook: reviewers include the hook address or code hash in the value.
  - The forwarding gas per call is 300,000 (was 100,000), so a record that fills the 4,096-byte return bound can be read from storage (IR-03). The worst case per lookup is two capped calls; on-chain callers should read `assay.*` keys or `canonicalHook`, or budget about 650,000 gas per forwarded key.

## D-025: Parent name renewal

- Status: Accepted, 2026-12-05 (resolves Q-002 and the open item in D-009). The initial registration duration is a deployment parameter set by the maintainer at M4.4.
- Context: `AssayRegistry` owns the parent `.eth` name and has no function that calls ENS (I-14). On a fork, expiry stops every hook name, and after the 28-day grace period anyone can register the label and serve forged records (D-024, M3 review R-01). Facts at contracts-v2 `0f10caf` and on the live set: `ETHRegistrar.renew(RenewData{label, duration, referrer}, paymentToken)` and `renewBatch` can be called by anyone who pays; a name is renewable while registered and during `GRACE_PERIOD` (2,419,200 s, 28 days); `MIN_RENEW_DURATION` is 1 s; the registrar holds the renew role on the `.eth` registry, which extends the expiry without changing owner, subregistry or resolver. The price comes from a rent price oracle that the registrar's owner (ENS) can replace.
- Options compared:
  1. External, permissionless renewal through the live registrar, plus a long initial registration. No contract change. Anyone (maintainer, operators, any keeper) can renew. Fork evidence: renewal by an unrelated account keeps ownership and wiring; renewal during grace restores every hook name.
  2. A renewal entry point on `AssayRegistry`. The registrar charges `msg.sender`, so the registry would have to hold or pull payment tokens: new token accounting and new attack surface in a security-critical contract, with no capability that option 1 lacks.
  3. A prepaid escrow or keeper contract that renews automatically. Needs custody of funds, an assumption about future prices (the oracle can change) and, in practice, an administrator. Rejected for v1.
  4. A long initial registration alone. Reduces the frequency but not the need; adopted together with option 1.
- Decision: option 1 with option 4. The deployment script registers the parent for a long duration chosen by the maintainer (at least several years). The maintainer is responsible for renewing when less than 365 days remain; anyone else may renew at any time. The deployment checker and any Assay interface report the parent's expiry. `canonicalHook` (D-024) fails closed whenever Assay does not hold and route the parent.
- Recovery:
  - Before expiry: anyone renews.
  - Expired, within grace (28 days): hook names do not resolve and nothing is canonical; anyone renews and every name is restored with the same owner and wiring (fork test).
  - Released and not taken: anyone registers the label again with `AssayRegistry` as owner, subregistry and `AssayResolver` as resolver (the registry accepts the token from the `.eth` registry), paying the release premium; every name is restored (fork test). The registration must name `AssayRegistry` as owner directly: a name registered to another account and then transferred in may leave routing roles with others, and is then never canonical (independent review IR-05).
  - Taken by someone else: the namespace is lost until their registration lapses. Canonical checks reject it throughout. A new deployment with another parent label is the only other recovery.
- Trust assumptions: someone pays the renewal before the grace period ends; ENS keeps the registrar renewal path and a reasonable price oracle; ENS governance does not replace the root (M3 review R-I2).
- Consequences: Guarded swaps, bonds and slashing never depend on ENS (D-008), so a lapse affects identity and records only, not funds or the guarantee. No contract change was needed for renewal.
