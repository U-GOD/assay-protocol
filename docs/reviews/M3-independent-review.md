# M3 independent security review: AssayResolver and ENSv2 integration

- Date: 2026-12-05
- Scope: `contracts/src/registry/AssayResolver.sol`, the ENS-facing parts of `AssayRegistry` (`getResolver`, `getSubregistry`, `getParent`, `onERC1155Received`, record and status views, `setRecordsResolver`), `BondVault.isBonded`/`bondOf` as read by the resolver, `contracts/script/SetupReviewResolver.s.sol`, and the M3 tests (`test/registry/AssayResolver.t.sol`, `test/utils/RecordsResolverStubs.sol`, `test/fork/AssayEns.fork.t.sol`, `test/fork/ReviewResolver.fork.t.sol`). Code as of `920a8a3`.
- Reviewer: an agent instance with no involvement in M3, started fresh and told not to read `docs/reviews/M3-resolver-review.md` or rely on conclusions in comments or docs. It read the code and the pinned ENS sources (contracts-v2 `0f10caf`: `PermissionedRegistry`, `RegistryRolesLib`, `ETHRegistrar`, `AbstractETHRegistrar`, `PermissionedResolver`, `AbstractRecordResolver`, `EnhancedAccessControl`, `LibLabel`, `PRLib`), wrote reproduction tests, and reported findings. Claude Code (the implementer) verified each claim against the same sources before fixing, and the fixes were then reviewed again by the independent reviewer (section 5).
- Limit: the reviewer is another instance of the same model as the implementer, not a human auditor or a different organization. No external audit has been done.

## 1. Summary

No Critical, High or Medium finding. Three Low findings were fixed, one Low finding is a maintainer decision, and one Info finding was fixed.

| ID | Severity | Title | Status |
|---|---|---|---|
| IR-01 | Low | The review resolver administrator can write any reviewer's `assay.review.<id>` | Open: maintainer decision Q-006 |
| IR-02 | Low | Review records fall back to the review resolver's default record | Fixed (`3891753`); name binding documented |
| IR-03 | Low | The 100,000-gas forwarding cap dropped records from about 1.4 KB | Fixed (`3891753`) |
| IR-04 | Info | `canonicalHook` reverted, instead of failing closed, on a malformed non-reverting ENS answer | Fixed (`3891753`) |
| IR-05 | Low | Leftover routing-role holders on a parent transferred into the registry were not detected | Fixed (`3891753`); reproduced on live ENS |

## 2. Findings

### IR-01 (Low): review resolver administrator authority

`ReviewResolverSetup.deploy` grants the administrator `ROLE_SET_TEXT_ADMIN` on the root resource. With it, the administrator can grant itself root `ROLE_SET_TEXT` (`EnhancedAccessControl.grantRootRoles`, settable because it holds the admin role) and then `setText` any key on any name, including `assay.review.<id>` of any reviewer; it can also add writers to a reviewer's key or revoke a reviewer. Through `AssayResolver` that reads as the reviewer's own review.

- Bounds: nobody holds or can be granted `ROLE_UPGRADE` or `ROLE_LINK`; only `assay.review.*` keys are ever read from this resolver; review records are advisory and no guard, bond or slashing logic reads them.
- Evidence: source citation (`EnhancedAccessControl` L134-140, L428-436; `PermissionedResolver` L221-228, L254-261). The fork test `test_adminOnboardsReviewer` shows the grant path.
- Resolution: this is the open maintainer decision Q-006 (keep, keep in a multisig, or renounce after onboarding). Options and a recommendation are in `docs/STATUS.md`.

### IR-02 (Low): review default record

`PermissionedResolver._record` (L381-387) answers a node with no record of its own from the default record, created by writing to the root name `0x00`. A reviewer who wrote its key on the root name published that value as its review of every hook without its own record, including hooks registered later; the value vanished from a hook as soon as anyone wrote any key on that hook.

- Reproduction: `M3IndependentReviewTest.test_IR02_reviewDefaultRecord_blanketAndSuppressed` passed against `920a8a3` (a model of the cited record selection).
- Fix: `AssayResolver` forwards `assay.review.<id>` only if `getRecordId(node)` on the review resolver is non-zero (gas-capped static call; a failure or malformed answer is empty).
- Regression: `test_IR02_reviewDefaultRecord_neverServed`, `test_forward_reviewKeysOnlyFromReviewResolver`, and on the live PermissionedResolver `AssayEnsForkTest.test_IR02_IR03_liveReviewResolver_defaultRecordAndLongValue`.
- Not changed, documented: a review is attached to a name, not to a hook. A review written for a label before it is bound applies to whoever binds it first (`test_IR02_reviewIsBoundToName_documented`). Reviewers include the hook address or code hash in the value; clients compare it with `assay.hook` and `assay.codehash` (`docs/OPERATORS.md`).

### IR-03 (Low): forwarding gas cap below the return-size bound

The specification bounds forwarded answers at 4,096 bytes, but at 100,000 gas a storage-backed value stopped being readable at 1,448 bytes (about 2,100 gas per 32-byte word), so long agent records and reviews read as empty with no error.

- Reproduction: `test_IR03_gasCap_dropsLongStorageRecords` passed against `920a8a3`.
- Fix: `FORWARD_GAS` is 300,000. A storage-backed value of 3,968 bytes, the largest that fits the return bound through `resolve`, now passes; one more word is empty.
- Regression: `test_IR03_longStorageRecords_passUpToReturnBound`; on the live PermissionedResolver proxy through the Universal Resolver, a 3,900-byte review passes.
- Cost: the worst case per lookup is two capped calls (600,000 gas) plus overhead, bounded by `test_forward_hostileRecordsResolvers_yieldEmpty_boundedGas` (now expressed as `2 * FORWARD_GAS + 100,000`). Only lookups of the hook's own non-`assay.` keys pay it.

### IR-04 (Info): canonical check could revert

Solidity `try`/`catch` does not catch failures to decode a callee's return data, so an ENS registry answering with empty data made `canonicalHook` revert, contrary to the documented fail-closed rule. Practically unreachable (the root is immutable and the `.eth` registry is called only after it matches the root's answer).

- Reproduction: `test_IR04_canonicalHook_malformedEnsReturn_reverts` passed against `920a8a3`.
- Fix: every ENS read in the check is a low-level static call that requires at least one word of return data and compares whole words (an address with dirty high bits does not match).
- Regression: `test_IR04_canonicalHook_malformedEnsReturn_failsClosed`.

### IR-05 (Low): leftover routing roles after a transfer into the registry

`PermissionedRegistry.unsafeTransfer` (L185-190) transfers with `safe = false`, which skips the only-assignee check and moves only the sender's roles (L528-547). A registrant receives `ROLE_SET_RESOLVER`, `ROLE_SET_SUBREGISTRY` and their admin roles (`ETHRegistrar` `REGISTRATION_ROLE_BITMAP`), so it can grant them to another account first.

Attack path, in the "released and not taken" recovery case of D-025: a stranger registers the released parent to itself routed to Assay, grants `ROLE_SET_RESOLVER` to an accomplice, and `unsafeTransfer`s the token to `AssayRegistry`. The registry owns the parent and `canonicalHook` vouched for it, while the accomplice could re-route every hook name at any time and `AssayRegistry` has no function to revoke it.

- Reproduction: `AssayEnsForkTest.test_IR05_transferredInWithLeftoverRole_notCanonical` on live ENS (Sepolia fork): the transfer succeeds, the registry owns the parent, names resolve through Assay, and the accomplice then re-points the parent's resolver.
- Fix: `canonicalHook` also requires `isOnlyAssignee(tokenId, ROLE_SET_SUBREGISTRY | ROLE_SET_SUBREGISTRY_ADMIN | ROLE_SET_RESOLVER | ROLE_SET_RESOLVER_ADMIN, AssayRegistry)` on the `.eth` registry. A parent registered directly to the registry (the deployment and the documented recovery) passes; the fork lifecycle, renewal and recovery tests pass with the check.
- Regression: the fork test above and `test_canonicalHook_IR05_routingRolesHeldByAnother`. D-025 now states that recovery must register the parent directly with `AssayRegistry` as owner.

## 3. Concerns examined without a finding

- Universal Resolver multicall: `AssayResolver` does not implement multicall in `resolve`; whether the live Universal Resolver splits multicalls first was not verified. A multicall would revert (`NodeMismatch`), which fails closed.
- Labels written as `[labelhash]`: would give a different namehash and fail closed.
- Root role holders on the live `.eth` registry (ENS governance) can act on any name; this is the ENS trust assumption already recorded (R-I2, D-025).

## 4. Areas reviewed

| Area | Conclusion | Evidence |
|---|---|---|
| Canonical check | Checks the root's `eth` routing, the parent's subregistry and resolver, ownership of the current token version, and (after IR-05) sole holding of routing roles, all at read time. During grace and after expiry, routing and owner read zero at the same instant resolution stops (`PermissionedRegistry` L280-289, L674-676). Re-registration bumps the token and role versions (L489-494), so a new owner fails. | `test_NX_canonical_tracksLiveRoutingAndOwner`, canonical unit tests, fork expiry, R-01, IR-05, renewal and recovery tests |
| Expiry, renewal, recovery | Renewal by anyone moves only the expiry (L243-259); grace renewal restores everything; recovery after release depends on a third party re-registering to the registry (D-025). | fork renewal and recovery tests |
| Protected keys and forwarding | `assay.` keys in any casing never reach the operator; only exact lowercase `assay.review.<id>` reaches the review resolver; answers must be one ABI-encoded string. | `testFuzz_NX_protectedPrefixCasing_neverForwarded`, forwarding unit tests |
| Fallback and impersonation | Parent gets only `description`; unbound, deeper and foreign names get nothing and are never forwarded; the node must match the name. | `test_NX_nonHookNames_neverForwarded`, name tests, fork fallback and impersonation tests |
| Status, guardability, bond, code hash, strikes | Records match registry and vault state in every status; `assay.guardable` equals the router's precondition; hallmark values only while Active. | records tests, `testFuzz_guardableMatchesGuardView` |
| Review resolver | Only the administrator's text-admin role and per-key reviewer roles; no upgrade or link role exists or is grantable. | `ReviewResolverForkTest`; IR-01 |
| Gas, return data, reverts, griefing | Hostile records resolvers yield empty values within bounded gas and cannot affect another hook. | `test_NX_hostileOperator_doesNotAffectOtherHooks`, hostile-resolver test |

## 5. Post-fix review

The independent reviewer reviewed commits `0f0809c` to `d27dc23` after they were made, and added `contracts/test/review/M3PostFixReview.t.sol` (6 tests). Verdict: IR-02 to IR-05 resolved, no bypass found, nothing new above Info.

| Item | Result | Evidence |
|---|---|---|
| IR-05 role bitmap and `isOnlyAssignee` | Resolved. The bitmap is exactly the set-subregistry and set-resolver roles and their admin roles. A token holder can grant only regular roles on a token resource (`PermissionedRegistry` L620), so these are the only roles a previous holder could leave behind; unregister, renew and set-parent cannot be granted by a registrant. `isOnlyAssignee` is applied through the registry's anyId overrides (L393-400, L423-430). A legitimate parent cannot fail it: a registrar mint gives the registry each role once, and regeneration and renewal do not change the role resource or the counts. | `test_PF_isOnlyAssignee_model`; fork renewal and grace tests assert `canonicalHook` positive through the new check |
| IR-04 `_ensRead` | Resolved. Whole-word comparisons reject dirty high bits; a revert, a codeless target or a short return is false; an oversized return is read from its first word, as an ABI decoder would. | `test_PF_ensRead_correctWord_isCanonical`, `test_PF_ensRead_dirtyHighBits_failClosed`, `test_PF_ensRead_shortAndOversized` |
| IR-02 `getRecordId` gating | Resolved. The node passed is the one `resolve` already checked against the name; nobody holds or can be granted the link role; a review resolver without `getRecordId` yields empty (fail closed). | `test_PF_reviewResolverWithoutGetRecordId_failsEmpty` |
| IR-03 gas | No cross-hook griefing. A hostile records resolver costs about 650,000 gas per non-`assay.` key of its own hook (was about 210,000); an on-chain caller with less gas reverts on that hook's forwarded keys only. Documented in D-024 and `docs/OPERATORS.md`. | `test_PF_gas_hostileRecordsResolver_worstCase` |
| Other regressions | None in code. The stale specification text it found (plan 5.5, D-024, `docs/OPERATORS.md`) was updated. | 55 of 55 offline resolver, regression and post-fix tests |

Residual (Info): after the IR-05 transfer-in trap, the leftover role keeps the namespace non-canonical until the name lapses, because `AssayRegistry` cannot revoke it. This fails closed and only arises after the namespace was already lost.

## 6. Conclusion

B7 is closed: the ENS integration has had an independent review, every code finding is fixed, and the fixes were reviewed again after implementation. IR-01 remains a maintainer decision (Q-006). The residual assumptions are unchanged: ENS governance and root role holders on the `.eth` registry (R-I2), and that someone renews the parent (D-025). No external audit has been done.
