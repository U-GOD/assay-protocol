# Assay frontend: routes

Status: Stage 2 proposal, 2026-12-05. Every route lists its data source, so that no screen is designed around data the protocol does not have.

## 1. Public site (`console/src/app/(site)`)

Layout: site navigation (Protocol, How it works, Security, Documentation, and "Open the app"), footer. Static, light theme by default.

| Route | Purpose | Content and sources |
|---|---|---|
| `/` | Answer what Assay is and why it matters, in one read | Hero with the measurement scale (example values, labeled). Then, in order: the problem (declared versus actual behavior); the seven-step flow; the architecture diagram; assurance boundaries; a demonstration with the honest and the bait fixtures; technical credibility; a final call to action. Every claim maps to `PRODUCT_BRIEF.md` section 2. |
| `/protocol` | The components and how they connect | Architecture diagram (PoolManager, hooks, AssayRouter, CurveMeter, AssayRegistry, BondVault, ENSv2, AssayResolver, review resolver), the contract responsibilities table (plan 2.1), and the parameters (plan section 6). |
| `/how-it-works` | The mechanism in depth for non-developers | Registration, hallmark, bond, baseline, measured swap, the three outcomes, suspension and bond settlement, with the bound formula and a worked example. |
| `/security` | What is guaranteed, what is not, and the evidence | Supported and unsupported scope (D-001, D-023), trust assumptions (plan 2.4), invariants in plain language, the review history (`docs/reviews/`) stated as internal reviews, "no external audit", and known risks (plan section 12). No disclosure policy until one exists. |

`/ecosystem` is omitted: there are no integrations or partners to show.

Footer links (verified): repository `https://github.com/U-GOD/assay-protocol`, documentation, application, license (MIT, with CurveMeter under BUSL-1.1, D-004).

## 2. Application (`console/src/app/app`)

Layout: application bar (Overview, Hooks, Swap, Activity, Reviews), network selector, account control. Every data panel shows the block it was read at. As built in F5: Overview, Hooks, Activity and Reviews; Swap, the network selector and the account control arrive with F6 and F7, and nothing links to them before then. Fixture data shows "Fixture data, not read from a chain." where a block would be, and the persistent fixture banner.

| Route | Purpose | Data sources | Key states |
|---|---|---|---|
| `/app` | Protocol overview for the selected network | Counts by status from `HookRegistered` logs and `statusOf`; `totalBonded`, `totalClaimable`, `burned`; the latest events; the connected account's claimable bounty | No deployment on this network; no hooks yet; RPC error |
| `/app/hooks` | Find and compare hooks | `HookRegistered` logs, `record`, `guardView` | Filters with real data only: status, guardable, pending loosening. Sort by name, strikes or bond. |
| `/app/hooks/[address]` | Everything about one hook | `record`, `guardView`, `pendingHallmark`, `bondOf`, `hookPermissions`, ENS records and `canonicalHook` (ENS networks only), events for this hook, reviews | Unknown address; not registered; ENS unavailable on this network; suspended with a frozen bond (settle action after `BOUNTY_DELAY`); revoked |
| `/app/swap` | Guarded swap (query `?hook=` and `?pool=` preselect) | Pools from the stack manifest or `Initialize` logs for registered hooks; `guardView`; token balances and allowance; simulation; receipt logs | Every state in `ARCHITECTURE.md` section 6; wallet not connected (form and hallmark visible, nothing to simulate); wrong network; no guardable pool; network without transactions (public, or no RPC endpoint). Built in F6 against fixtures |
| `/app/activity` | Protocol history | Router, registry and vault events from the deployment block | Filters by event type and hook; empty; partial range loaded |
| `/app/reviews` | Reviews published under hook names | `assay.review.<id>` through `AssayResolver` for known reviewer ids (deployment configuration) | No review resolver on this network; no reviewers onboarded (expected at launch); reviews present |
| `/app/operate` | Operator actions (FD-4, later milestone) | `isNamer`, `register`, `bond`, `activate`, `proposeHallmark`, `beginUnbond`, `cancelUnbond`, `withdraw`, `reinstate`, `retire` | Not an operator; hook address carries rejected permission bits; timelock pending |

No `/app/settings`: theme and network live in the application bar.

## 3. Documentation (`console/src/app/docs`)

Layout: documentation header (product switch, search), left sidebar, article, right table of contents, previous and next links. Each page states its status when it describes something planned, and labels local DevStack data, example values and the absence of live data. The sidebar order is defined once in `console/src/app/docs/nav.ts`; a unit test checks that it matches the pages one to one. Search reads `/docs/search-index.json`, which is built from the MDX sources.

| Section | Pages (slug under `/docs`; `developers/devstack` replaces the planned `developers/anvil`) |
|---|---|
| Getting started | introduction (served at `/docs` itself), `concepts`, `quickstart`, `networks`, `requirements`, `limitations` |
| Protocol concepts | `concepts/hook-identity`, `concepts/ens`, `concepts/hallmarks`, `concepts/envelope`, `concepts/bonds`, `concepts/baseline`, `concepts/measurement`, `concepts/violations`, `concepts/suspension`, `concepts/reviews` |
| Architecture | `architecture/overview`, `architecture/contracts`, `architecture/router`, `architecture/curvemeter`, `architecture/registry`, `architecture/bondvault`, `architecture/resolver`, `architecture/ens`, `architecture/lifecycle`, `architecture/failures`, `architecture/trust` |
| Hook operator guide | `operators/prepare`, `operators/register`, `operators/hallmark`, `operators/bond`, `operators/supported-paths`, `operators/monitor`, `operators/violations` |
| User guide | `users/wallet`, `users/discover`, `users/assurance`, `users/swap`, `users/results`, `users/failures` |
| Developers | `developers/install`, `developers/repository`, `developers/local`, `developers/devstack`, `developers/foundry`, `developers/sdk` (marked planned until `sdk/` is released), `developers/interfaces`, `developers/events`, `developers/errors`, `developers/examples`, `developers/testing` |
| Security | `security/threat-model`, `security/assumptions`, `security/measurement`, `security/tokens`, `security/failures`, `security/limitations` |
| Reference | `reference/addresses` (only deployed networks; none public yet), `reference/abis`, `reference/sdk`, `reference/events`, `reference/errors`, `reference/parameters`, `reference/glossary` |

Sources for the content:
- `docs/IMPLEMENTATION_PLAN.md`, `docs/DECISIONS.md`, `docs/OPERATORS.md` and `docs/DEPLOYMENTS.md`;
- the contracts' NatSpec;
- the tests named in the plan.

Each technical page follows the template the brief requires: purpose, why it exists, prerequisites, steps, expected output, common errors, security considerations, limitations.
