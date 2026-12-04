# G3: ENSv2 end-to-end integration (feasibility record)

Status: **PASS WITH RESTRICTIONS** (2026-12-03). Historical evidence record. The production design is in `docs/IMPLEMENTATION_PLAN.md` and decisions D-006 to D-010, D-013 and D-016.

Archived spike sources and log: `research/feasibility/g3/`. Not part of the build.

## Question

Can the live ENSv2 deployment on Sepolia support an Assay subregistry with canonical hook names, records computed from Assay registry state, an explicit suspended status, isolation from fake names, protected hallmarks with a timelock, and per-reviewer record keys?

## Environment

- forge 1.9.0, solc 0.8.26, `via_ir`.
- **Fork** of Ethereum Sepolia (chain 11155111) at block `12265490`, via `https://ethereum-sepolia-rpc.publicnode.com`. Nothing was deployed to the live network.
- ENS source read at `contracts-v2` `0f10caf50054f1af96197350aed6a4f072e4f205` (branch `deploy/mainnet-v2-20261002`, the live set) and `48b3e2d39513b9dd32ef1850877a29009bc807b9` (`main`, not live).

## Spike contracts

- `AssayRegistrySpike`: implements `getSubregistry` (always zero: hook names are leaves), `getResolver` (the Assay resolver for registered labels), `getParent`, `onERC1155Received`. Holds label/hook binding, operator, pinned code hash, status, active and pending hallmark with a 2-day timelock, and a reporter address standing in for the router. A variant flag makes `getResolver` return zero for suspended hooks, used only to demonstrate the fallback problem.
- `AssayResolverSpike`: ENSIP-10 `resolve(name, data)`; serves `addr`, `addr(60)`, `text` (`assay.status`, `assay.hallmark`, `assay.hook`, parent `description`) and ENSIP-24 `data(assay.hallmark)`. Checks that the node in the calldata equals the namehash of the name. Forwards `assay.review.*` text keys to a review resolver.
- `FakeAssayResolver`: a wildcard resolver that impersonates Assay records on an unrelated name.
- Hook stubs: `Ownable` owner, `IContractNamer`, and plain.

## Results

`forge test --fork-url https://ethereum-sepolia-rpc.publicnode.com --fork-block-number 12265490 -vv`: **6 passed, 0 failed**.

| Requirement | Test | Outcome |
|---|---|---|
| Parent name owns the namespace | `test_e2e_namespace_binding_resolution_suspension` | `assayg3spike.eth` registered through the live `ETHRegistrar` with MockUSDC; subregistry = Assay registry; resolver = Assay resolver; ERC-1155 token owned by the Assay registry |
| Hook name registration | same | `bait.assayg3spike.eth` registered by the hook's `Ownable` owner |
| Canonical binding | same, `test_permissions_and_timelock` | namer rule enforced; non-namer, plain contract, duplicate hook, duplicate label and uppercase label all rejected; `IContractNamer` hook accepted |
| Records from registry state | same | `addr` = hook; `assay.status` = `active`; `assay.hallmark` = `v1;maxLpFeePips=3000;maxExtraBps0to1=10;maxExtraBps1to0=10`; `data(assay.hallmark)` decodes to the struct |
| Universal Resolver resolution | same | `findResolver` returns the Assay resolver at offset 0 |
| Explicit suspended status | same | after `suspend`: `assay.status` = `suspended`, hallmark text and data empty, `addr` still returns the hook |
| No leak via ancestor or wildcard | same | unregistered sibling and deeper name are served by the ancestor resolver but get no Assay records; parent name has no `assay.status` |
| Null-resolver variant | `test_variant_nullResolver_fallsBackToAncestor` | **leak demonstrated**: when the child resolver is nulled on suspension, resolution falls back to the parent resolver, which served stale `active` |
| Fake names | `test_fakeNamesDistinguishable` | forged name returns `active`; client check `UniversalHelper.findParentRegistry(name) == AssayRegistry` and `hookOfLabel` and `addr` agreement accepts the real name and rejects the forged one (`findParentRegistry` returned `0x0`) |
| Permissions and timelock | `test_permissions_and_timelock` | neither registrant nor operator can change the parent's subregistry or resolver; loosening queued and invisible through the Universal Resolver until maturity, then visible without a further transaction; tightening immediate; mixed change treated as loosening; operator-only proposals; reporter-only suspension; hook ownership transfer leaves the operator unchanged |
| Router lookup | e2e test | one direct read keyed by hook address, about 16.3k gas, versus about 115k to 117k gas for one Universal Resolver text lookup (warm, fork; two runs) |
| Reviewer isolation | `test_reviewResolver_perKeyRoles` | proxy of the live `PermissionedResolver` implementation; reviewer granted `setText` for `assay.review.r1` can write that key on any name, cannot write `assay.review.r2` or `assay.status`; operator cannot write reviewer keys; reads flow Universal Resolver → Assay resolver → review resolver |
| Reverse naming | `test_reverseAdapters_onFork` | live adapters: stranger `setName` reverts; operator `claim` and `setName` succeed; `UniversalResolver.reverse(hook, 60)` returns `bait.assayg3rev.eth` |

## Findings and corrections

1. **Stale addresses in documentation.** The ENS docs and the `main` branch deployment files list an ENSv2 set (registrar `0xa444...`, ETHRegistry `0x67b7...`, adapters `0x94e6...` and `0x1f7b...`) that is not on the live Universal Resolver's path. The first fork run registered a name in the stale ETHRegistry and the live Universal Resolver walked `0xB458...` → `0xD4eB...` and could not see it. The live set comes from branch `deploy/mainnet-v2-20261002` and is recorded in `docs/DEPLOYMENTS.md`.
2. **Stale adapters are not controllers** of the v1 reverse registrars (`controllers(adapter)` = false). The live adapters are controllers.
3. **PermissionedResolver API**: the live implementation matches the documentation (`grantSetterRoles`, per-key roles across all names, name-based setters). The `main` branch has a different, per-name and per-key API. An earlier reading of `main` was therefore wrong for the live deployment.
4. **Universal Resolver** calls only `getResolver` and `getSubregistry` on registries, and always calls `resolve()` on an ENSIP-10 resolver even for an exact match. Registry navigation lives on `UniversalHelper`. The live resolver applies name normalization.
5. **Ancestor fallback** is real and must be designed around: never null a hook name's resolver (D-007).
6. **A contract that owns a `.eth` name must implement `onERC1155Received`**; registration to the test contract failed with `ERC1155InvalidReceiver` (selector `0x57f447ce`).

## Restrictions and open items

- Fork only; no live deployment (requires approval).
- The spike registry is a minimal `IRegistry`, not a `PermissionedRegistry` subclass. Hook names are not tokens.
- Not tested: renewal of a contract-held parent name (the live `ETHRegistrar` source shows no public renewal function; open question Q-002), parent expiry behavior across all hook names, agent names under a stock ENS registry.
- Proxy and `DELEGATECALL` detection at registration was not attempted (open question Q-003).
