# M3 security review: AssayResolver and ENSv2 integration

- Date: 2026-12-05
- Scope: `contracts/src/registry/AssayResolver.sol` (from `fd63f4a`), its tests (`contracts/test/registry/AssayResolver.t.sol`, `contracts/test/fork/AssayEns.fork.t.sol`), and the ENS-facing parts of `AssayRegistry` (`getResolver`, `getSubregistry`, `getParent`, `onERC1155Received`).
- Reviewer: Claude Code, the same agent that implemented M3.1. This is a focused review, not an independent one. M3.1 and M3.3 stay TESTED until a different reviewer (the maintainer or another reviewer) signs off.
- ENS reference: contracts-v2 `0f10caf` (`ETHRegistrar`, `AbstractETHRegistrar`, `PermissionedRegistry`, `PermissionedResolver`), read at that commit, and the live Sepolia set in `docs/DEPLOYMENTS.md`.

## 1. Summary

Two Low findings, both in the on-chain canonical check `canonicalHook`, both fixed with tests. No finding in the record computation, the protected-key rule, forwarding, or status reporting.

| ID | Severity | Title | Status |
|---|---|---|---|
| R-01 | Low | `canonicalHook` vouches for a namespace Assay no longer owns | Fixed; reproduced on the fork before the fix |
| R-02 | Low | `canonicalHook` trusts the `.eth` registry fixed at deployment without checking the root | Fixed |
| R-I1 | Info | A canonical answer is valid only at the block it is read | Documented |
| R-I2 | Info | Replacement of the whole ENS root or Universal Resolver by ENS governance is not detectable on-chain | Documented trust assumption |

## 2. Findings

### R-01 (Low): canonical check accepted a parent owned by someone else

`canonicalHook` checked that the `.eth` registry routes the parent label to `AssayRegistry` and `AssayResolver`. It did not check who owns the parent. After the parent expires and is released (28-day grace period, see D-025), anyone can register it, set the subregistry and resolver to the Assay contracts, and pass the check. Records are then still computed by Assay, so they are true at that moment, but the new owner can change the subregistry or resolver at any time and serve anything under the same names. A client that verified once and kept trusting the name would be misled; the protocol's premise (D-009) is that `AssayRegistry` holds the parent.

- Reproduction: `AssayEnsForkTest.test_R01_parentRoutedToAssayByAnotherOwner_notCanonical`. Against `fd63f4a` it failed with `canonicalHook` returning the hook while `ownerOf(parent) == stranger`.
- Fix: `canonicalHook` also requires `ownerOf(getTokenId(labelId(parent))) == AssayRegistry` on the `.eth` registry. Unit test `test_canonicalHook_R01_parentOwnedByAnother`.

### R-02 (Low): canonical check trusted a possibly superseded `.eth` registry

`AssayRegistry.ethRegistry` is fixed at deployment. If ENS re-points `eth` in the root registry to a new `.eth` registry (the Sepolia set has been replaced before; `docs/DEPLOYMENTS.md`, "Superseded addresses"), the Universal Resolver would stop routing to Assay, while `canonicalHook` kept answering from the old registry and would vouch for names that clients resolve elsewhere.

- Fix: `AssayResolver` takes the pinned root registry in its constructor (`rootRegistry`, immutable) and `canonicalHook` requires `rootRegistry.getSubregistry("eth") == registry.ethRegistry()`. Every ENS call in the check is wrapped so that a revert counts as "not canonical". Unit tests `test_canonicalHook_R02_rootReroutesEth`, `test_canonicalHook_ensRevert_failsClosed`; the fork suite asserts the live root routes `eth` to the pinned `.eth` registry.

### R-I1 (Info): point-in-time answer

`canonicalHook` and every record reflect the state at the block they are read. A client must check per decision, not cache. Recorded in D-024 consequences.

### R-I2 (Info): ENS root replacement

If ENS governance replaced the root registry itself, or the Universal Resolver's root, neither `canonicalHook` nor `UniversalHelper` could tell from Assay state. Assay's ENS wiring is immutable (I-14), so recovery would be a new Assay deployment. This is an ENS trust assumption, recorded in D-025.

## 3. Areas reviewed without findings

| Area | Conclusion | Evidence |
|---|---|---|
| Protected `assay.*` records | Computed from registry and vault state at read time; the resolver has no storage besides immutables and no setter. `assay.` keys, in any casing, are never forwarded; `assay.review.<id>` goes only to the review resolver; unknown `assay.` keys are empty. | `test_forward_neverForAssayKeys`, `test_forward_reviewKeysOnlyFromReviewResolver`, fork `test_reviewResolver_forwarding_and_protectedKeys` (a review-resolver role on `assay.status` changes nothing) |
| External forwarding | Static calls only; a state-writing target fails. Codeless targets return empty. Answers must be exactly one ABI-encoded string; anything else is empty. | `test_forward_hostileRecordsResolvers_yieldEmpty_boundedGas`, `testFuzz_forward_arbitraryReturnPayload` (5,000 deep), `testFuzz_forward_validStringPassesThrough` |
| Gas and return-data limits | 100,000 gas per forwarded call, at most two per lookup; return data over 4,096 bytes is not copied. A gas burner, a 100 KB return and an oversized well-formed answer all yield empty within bounded gas. | `test_forward_returnBound` (catches removal of the size limit), hostile-resolver test |
| Name matching and node check | Only exact `<label>.<parent>.eth` with a bound label gets hook records; the parent gets only `description`; deeper names, unbound siblings, other parents and non-normalized labels get nothing; malformed DNS names and mismatched nodes revert. | `test_unboundSibling_deeperName_otherParent_getNothing`, `test_nodeMismatch_reverts`, `test_malformedInput_reverts`, `testFuzz_arbitraryNames`, `testFuzz_unboundLabelsGetNothing` |
| Parent resolver fallback | Bound labels always resolve to `AssayResolver` at offset 0 in every status; unbound and deeper names fall back to `AssayResolver` as the parent's resolver and get nothing. | fork `test_lifecycle_throughUniversalResolver`, `test_parentFallback_givesNothing` |
| Expiry and re-registration | An expired parent stops all resolution and the canonical check; after release, a stranger's namespace (impersonating or even routed to Assay) is never canonical; renewal and re-registration to the registry restore it. | fork `test_parentExpiry_canonicalCheckFailsClosed`, `test_R01_*`, `test_renewal_*`, `test_recovery_afterRelease_reRegisterToRegistry` |
| Status transitions | `assay.status` matches the registry in every reachable status; `assay.revocation` distinguishes retirement from three strikes; hallmark, pending and `data(assay.hallmark)` are withheld unless Active; revoked labels stay bound. | `test_records_*`, fork lifecycle and revocation tests |
| Guardability | `assay.guardable` equals the router's precondition (Active, code hash, bond counting) over random histories. | `testFuzz_guardableMatchesGuardView` (5,000 deep), `test_unbonding_guardableUntilWithdrawable`, `test_codeChange_guardableFalse` |
| Impersonation | Names outside the namespace with fake records, and the real resolver set on unrelated names, are never canonical and get no Assay records. | fork `test_impersonation_isDetected`, `test_unregisteredHook_hasNoName` |

## 4. Mutation results

Resolver unit suite, sources restored byte for byte afterwards.

| Mutation | Failing tests |
|---|---|
| `assay.` keys forwarded | 17 |
| Hallmark published in any status | 6 |
| Node check removed | 1 |
| Canonical check ignores parent routing | 1 |
| Guardable ignores the bond | 2 |
| Deeper names matched (length check removed) | 0: equivalent, the suffix comparison already rejects them |
| Return size unbounded | 1 (after adding `test_forward_returnBound`; the first campaign exposed the gap) |
| Owner check dropped (R-01) | 1 |
| Root check dropped (R-02) | 1 |
| ENS revert counted as canonical | 1 |

## 5. Conclusion

After R-01 and R-02, no open finding. The residual assumptions are ENS governance (R-I2) and that someone keeps the parent renewed (D-025). Independent sign-off is still required before M3.1 and M3.3 are REVIEWED.
