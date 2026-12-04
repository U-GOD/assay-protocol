# AGENTS.md: Shared engineering manual for Assay

Every AI coding agent (Claude Code, Cursor, DeepSeek, or any other) and every human contributor reads this file before changing anything in this repository. Agent-specific files such as `CLAUDE.md` add responsibilities; they never override this file.

The repository is the project memory. Do not rely on chat history, previous sessions, or another agent's summary. If something is not written in this repository, it is not an established fact.

---

## 1. Read order

Before your first edit in a session, read in this order:

1. `AGENTS.md` (this file).
2. Your agent file, if one exists (`CLAUDE.md` for Claude Code).
3. `docs/STATUS.md`: current state, task claims, latest handoff note.
4. `docs/DECISIONS.md`: accepted architectural decisions. These are binding.
5. The section of `docs/IMPLEMENTATION_PLAN.md` for the task you are about to do, plus the component specification it references.
6. The source files and tests you will touch, and every file that imports them.

Read only what the task needs. The plan is long on purpose; you do not need all of it for every task.

### Source-of-truth hierarchy

When documents disagree, the higher entry wins, and the disagreement must be recorded as an open question in `docs/STATUS.md`:

1. `docs/DECISIONS.md` (accepted decisions)
2. `AGENTS.md`
3. `docs/IMPLEMENTATION_PLAN.md` (specifications, invariants, milestones)
4. Code and tests
5. `README.md` (public description; must follow the above)

Evidence from the feasibility spikes lives in `docs/feasibility/` and `research/feasibility/`. It is a historical record; do not edit it except to fix factual errors, and say so in the commit message.

---

## 2. What Assay is

Assay is a protocol that measures what a Uniswap v4 hook actually does to a trade and compares it with what the hook's operator has declared.

- A hook operator registers the hook under an ENSv2 name in the Assay namespace and publishes a **hallmark**: a machine-readable declaration of the maximum LP fee and the maximum extra cost the hook may impose, per swap direction.
- The **AssayRouter** executes guarded single-hop swaps. Before the swap it computes, with **CurveMeter**, exactly what the pool's own concentrated-liquidity curve would pay at the declared maximum fee. After the swap it compares the actual result with that baseline.
- If the hook stayed within its hallmark, the trade settles. If it did not, the trade is undone, and a qualifying violation is recorded on-chain, the hook is suspended, and part of the operator's bond becomes a bounty.
- **AssayRegistry** holds hook identity, hallmarks, code hashes and status. It is also the ENSv2 subregistry for the Assay namespace. **AssayResolver** publishes registry state as ENS records. **BondVault** holds operator bonds.

What Assay does not do: it does not stop a hook from misbehaving toward other routers, it does not make any hook "safe", and ENS suspension does not disable a hook outside Assay-aware execution paths. Never write documentation or code comments that claim otherwise.

## 3. Objectives and non-goals

Objectives (v1):

1. Exact, reproducible hook-free baseline for supported pools (G1 showed bit-exact equivalence).
2. Guarded single-hop swaps whose cost is provably within the declared envelope, or which do not execute.
3. On-chain, oracle-free violation evidence, with slashing only for clean, complete measurements.
4. ENSv2 identity, publication and explicit status for hooks, consumable by agents and clients.
5. A repository other agents can continue from without the original conversations.

Non-goals (v1): multi-hop slashing, custom-curve or aggregator hooks, native ETH pairs, fee-on-transfer or rebasing tokens, protection for non-Assay execution paths, upgradeable contracts, governance.

## 4. Architecture at a glance

```
contracts/src/meter/CurveMeter.sol       hook-free baseline (library, extsload reads)
contracts/src/router/AssayRouter.sol     guarded execution, inner measured frame, settlement
contracts/src/registry/AssayRegistry.sol hook binding, hallmarks, status; ENSv2 IRegistry
contracts/src/registry/AssayResolver.sol computed ENS records (ENSIP-10)
contracts/src/vault/BondVault.sol        bonds, freeze, bounty, burn
```

The full architecture, data flows, invariants and specifications are in `docs/IMPLEMENTATION_PLAN.md`. Do not re-derive them; read the relevant section.

## 5. Repository structure

```
AGENTS.md, CLAUDE.md, README.md        instructions and public description
.hackathonos/project-context.md        bridge for the HackathonOS project loop
docs/IMPLEMENTATION_PLAN.md            architecture, specifications, milestones, task packages
docs/STATUS.md                         task tracker, claims, handoff log
docs/DECISIONS.md                      architectural decision record (binding)
docs/DEPLOYMENTS.md                    pinned external addresses, code hashes, blocks
docs/feasibility/                      G1 and G3 findings (evidence, read-only)
research/feasibility/                  archived spike sources and logs (not built)
contracts/                             Foundry project (foundry.toml lives here)
  src/                                 production contracts
  test/                                tests, grouped by component
  test/utils/                          shared test helpers and fixtures
  script/                              deployment scripts
  lib/                                 git submodules (pinned)
sdk/, indexer/, agents/, console/      TypeScript packages (created by their milestones)
```

Do not create top-level folders that are not in this list without a decision entry.

## 6. Before you edit: inspection procedure

1. `git status` and `git log --oneline -15`. Do not start on a dirty tree you do not understand.
2. Read `docs/STATUS.md`. Confirm your task is NOT STARTED or assigned to you, and that its dependencies are COMPLETE or explicitly allowed to be in progress.
3. Claim the task (section 13) before editing code.
4. Read the files you will change and their tests. Search for every caller of a function before changing its signature.
5. Run the existing tests for the area (`forge test --match-path ...`) so you know the starting state.

## 7. Avoiding unnecessary rewrites

- Change the smallest set of files that completes the task.
- Do not reformat, rename, or reorganize code you are not otherwise changing.
- Do not replace a working implementation with a different design without a recorded decision.
- If you believe a component is wrong, write the evidence (a failing test or a precise argument) and record an open question. Do not silently rewrite it.

## 8. Established interfaces

Public and external function signatures, events, errors, storage layouts, and record keys listed in `docs/IMPLEMENTATION_PLAN.md` are frozen once their milestone is marked REVIEWED. To change one:

1. Add a `Proposed` entry to `docs/DECISIONS.md` with the reason, the affected callers, and the migration.
2. Set the task to BLOCKED with a pointer to the proposal.
3. Only the architecture owner (Claude Code, or the human maintainer) accepts or rejects it.

Cursor and DeepSeek must not change protocol invariants, contract interfaces, or security-critical logic without an accepted decision.

## 9. Solidity conventions

- Compiler `0.8.26`, EVM `cancun`, `via_ir = true` (required: the meter loop is stack-heavy). Settings live in `contracts/foundry.toml` only.
- SPDX header on every file. Production Assay code is MIT, except `CurveMeter.sol`, which is BUSL-1.1 because it is derived from Uniswap v4-core `Pool.sol` (see `docs/DECISIONS.md` D-004).
- Import Uniswap v4 code through the `v4-core/` remapping. Do not copy Uniswap source into `src/` except in CurveMeter, where the derivation is documented line by line.
- Custom errors, not revert strings. Every state change emits an event.
- Checks, effects, interactions. Treat every external call, every token, and every hook as hostile.
- No owner, pause, upgrade or admin path unless the specification defines it. No proxies.
- Explicit types for widths (`uint24` fees, `uint160` prices, `int128` deltas). Use `SafeCast` from v4-core where a narrowing cast can overflow.
- NatSpec on every external function: what it does, who may call it, what it reverts with.
- Keep accounting in one contract (BondVault). Every balance movement has a test.
- Fail closed: missing data, zero caps, unknown status, or an unexpected return length means revert or "not supported", never "allow".

## 10. TypeScript conventions

- Node 20 or newer (the dev machine has Node 26), `pnpm` as package manager, TypeScript strict mode, ESM.
- `viem` for chain access. No ethers in new code.
- Addresses come from one generated module that mirrors `docs/DEPLOYMENTS.md`; never hard-code addresses elsewhere.
- Every package has `pnpm test` and `pnpm build`. Tests use `vitest`.
- No hidden network calls in tests unless the test is tagged as a fork or live test.

## 11. Testing requirements

Every change ships with tests in the same milestone. Minimum per component:

- Unit tests for each state transition and each revert path.
- A negative test for every trust boundary: wrong caller, wrong hook, wrong code hash, replay, boundary timestamp, insufficient bond.
- Fuzz tests for arithmetic and bounds.
- Invariant tests for accounting (BondVault) and for PoolManager settlement (AssayRouter).
- Differential tests where a reference exists (CurveMeter against the real PoolManager; the SDK meter port against CurveMeter).
- Fork tests for anything that depends on live ENSv2 or Uniswap behavior. Fork tests pin a block number.

Rules:

- Do not weaken, skip, or delete a test to make a change pass. If a test is wrong, explain why in the commit message and in the status entry.
- Do not mock the property you claim to prove. A mocked PoolManager proves nothing about CurveMeter.
- A meter or measurement failure (out of gas, step cap, partial fill) is never evidence of hook misconduct. Tests must keep these paths distinct.
- Record the exact command and result for every milestone in `docs/STATUS.md`.

Commands (run inside `contracts/`):

```
forge build
forge test                                   # default profile, fast
FOUNDRY_PROFILE=deep forge test --mt test_campaign   # long differential campaigns
forge test --fork-url $SEPOLIA_RPC_URL --mp "test/fork/*"   # fork tests
forge snapshot                               # gas, when a milestone requires it
```

## 12. Security requirements

The protocol invariants are numbered in `docs/IMPLEMENTATION_PLAN.md` section 4 (I-1 to I-14). Every pull of work that touches a contract must state which invariants it affects and which tests cover them. In particular:

- Slashing requires a clean, complete measurement (single hop, full fill, within step and crossing caps, uncontaminated state, matching code hash). Anything else aborts without slashing.
- Trader funds are never moved before the measured frame succeeds.
- Only the router may record violations. Only the operator may change a hallmark, and loosening is always timelocked.
- The hook name resolver is never set to zero on suspension (ancestor fallback leaks stale records; see `docs/feasibility/G3-ensv2.md`).
- No external call after `PoolManager.swap` inside the measured frame, other than reads of PoolManager state.

Security-critical files (meter, router, registry, vault, resolver) require a REVIEWED status from Claude Code or the human maintainer before COMPLETE.

## 13. Task workflow, status and handoff

Task identifiers, owners and acceptance criteria are in `docs/IMPLEMENTATION_PLAN.md` section 9. State is tracked only in `docs/STATUS.md`.

Statuses:

| Status | Meaning |
|---|---|
| NOT STARTED | Nobody has claimed it. |
| IN PROGRESS | Claimed by a named agent; work has begun. |
| BLOCKED | Cannot proceed; the entry names the blocker and the decision needed. |
| IMPLEMENTED | Code written and compiles; required tests not yet all passing or not yet written. |
| TESTED | All required tests exist and pass; command and result recorded. |
| REVIEWED | Reviewed by the reviewer named in the task; findings resolved or recorded. |
| COMPLETE | Tested, reviewed where required, docs updated, acceptance criteria met. |

Generated code is not COMPLETE. COMPLETE requires every acceptance criterion in the task.

Claiming: change the task row to IN PROGRESS with your agent name and the date, commit `docs/STATUS.md` on its own, then start. Do not work on a task another agent has IN PROGRESS. Do not edit files owned by another IN PROGRESS task.

Handoff: when you stop (finished, blocked, or out of usage), append a handoff entry to `docs/STATUS.md` using the template in that file. It must name the last completed milestone, the exact files changed, tests run with results, failures, decisions made, open questions, and the exact next task. Commit it on its own.

## 14. Git and commit rules (strict)

The maintainer requires one file per commit. This is not optional.

1. Finish the change to one file. Validate it (build, test, or render) where that is possible.
2. `git add -- <that one path>`. Never `git add .`, `git add -A`, `git commit -a`, or a directory path.
3. `git diff --cached --name-only` must print exactly one path. Inspect `git diff --cached`.
4. `git commit -m "<type>(<scope>): <description>"`.
5. Verify: `git show --name-only --format= HEAD` prints one path.

Further rules:

- Conventional commit types: `feat`, `fix`, `test`, `docs`, `chore`, `refactor`, `perf`, `build`. Scope is the component (`meter`, `router`, `registry`, `resolver`, `vault`, `sdk`, `indexer`, `agents`, `deps`, `plan`, `status`).
- Messages describe the change to that file, in under about 72 characters. Not `update`, `fix`, `changes`.
- Never squash, amend to add another file, rebase published history, or force-push.
- A git submodule is added as two commits: `.gitmodules` first, then the submodule path.
- If a file needs more changes after its commit, make another commit for that same file.
- Do not commit files that fail to compile, unless the commit message and `docs/STATUS.md` state why (for example, an interface that a later file implements).
- Push only completed, tested milestones, and only when the maintainer has authorized pushing.
- Use the Git identity already configured on the machine. Never set or invent an identity.
- Never commit secrets, `.env` files, private keys, or RPC URLs that contain API keys.

## 15. Documentation requirements

- A milestone is not complete until the docs it changes are updated: specification changes in `docs/IMPLEMENTATION_PLAN.md`, decisions in `docs/DECISIONS.md`, addresses in `docs/DEPLOYMENTS.md`, state in `docs/STATUS.md`, user-facing behavior in `README.md`.
- Write plainly. No marketing language, no emojis, no em dashes, no claims about unimplemented features or unproven security properties.
- Distinguish verified facts (with a command, test, or source reference) from assumptions and open questions.

## 16. Dependencies

- Solidity dependencies are git submodules under `contracts/lib/`, pinned to a commit recorded in `docs/DEPLOYMENTS.md`. Current: Uniswap `v4-core` at `bea7f6d1c11cd5dc4f0d5151ffa37a1c239feee6` (which also provides forge-std, solmate and OpenZeppelin as nested submodules).
- ENS contracts are not imported. Assay uses minimal local interfaces verified against the live Sepolia deployment (D-006).
- Adding a dependency requires a reason in the commit message and a decision entry if it touches protocol code.
- Do not install global tools without the maintainer's approval.

## 17. Unresolved technical questions

If you hit a question the documents do not answer:

1. Do not guess on anything that affects funds, authorization, measurement, or interfaces.
2. Add it to the "Open questions" table in `docs/STATUS.md` with the evidence you have and the options.
3. Mark your task BLOCKED if it cannot proceed, or continue with the parts that do not depend on the answer.

## 18. Tools and skills

Use specialized capabilities instead of generic code generation. Availability differs by agent and machine; check before assuming.

### Verified available on the primary development machine (WSL, checked 2026-12-04)

| Tool | Use |
|---|---|
| Foundry (`forge`, `cast`, `anvil`) 1.9.0 | build, test, fuzz, invariant, fork tests, gas snapshots, on-chain reads |
| Node 26, `pnpm`, `npx` | TypeScript packages |
| `git` | version control (no `gh` CLI installed) |
| `python3` | small analysis scripts only |
| Public Sepolia RPC `https://ethereum-sepolia-rpc.publicnode.com` | fork tests and reads; rate-limited, no key |

### Not installed (would require approval to install)

Slither, Aderyn, Halmos, Echidna, Medusa, solc-select, GitHub CLI `gh`, bun. Security review currently relies on Foundry fuzz/invariant tests plus manual review with the audit skill below. If a static analyzer is later approved, add it here.

### Skills (HackathonOS, `C:\Users\HP\Documents\HackathonOS\skills\global`, WSL path `/mnt/c/Users/HP/Documents/HackathonOS/skills/global`)

| Skill | When to use it on Assay |
|---|---|
| `solidity-protocol/SKILL.md` | before writing or changing any contract: actors, state machine, invariants, Foundry evidence checklist |
| `contract-audit/SKILL.md` | security reviews (REVIEWED status), adversarial test design for router, vault, registry |
| `protocol-research/SKILL.md` | only when a task explicitly requires new external research |
| `agentic-commerce/SKILL.md` | agent milestones (ERC-8004, ENSIP-25/26 records, x402 if ever used) |
| `ethglobal-skills/SKILL.md` and `SPONSOR_RESOURCES.md` | prize qualification checks, sponsor documentation links |
| `frontend-evidence/SKILL.md` | console milestone only |
| `hackathonos-project/SKILL.md` | the HackathonOS execution loop; Assay maps its files in `.hackathonos/project-context.md` |

Candidate skills (`skills/candidates`, not approved as global) such as `tdd`, `handoff`, `code-review` and `writing-for-agents` may be read for guidance but are not authoritative.

Agents without filesystem access to HackathonOS: the essential rules from `solidity-protocol` and `contract-audit` are already reflected in sections 9, 11 and 12. Follow those sections.

### External references (read the relevant section, do not ingest whole sites)

- ENS docs for agents: `https://docs.ens.domains/llms.txt` (index) and `llms-full.txt`. Warning: the docs list stale ENSv2 Sepolia addresses. Use `docs/DEPLOYMENTS.md` only.
- Uniswap docs: `https://developers.uniswap.org/llms.txt`; individual pages as `https://developers.uniswap.org/llms.mdx/docs/<path>`.
- Uniswap official AI skills: `npx skills add Uniswap/uniswap-ai` (not installed locally; v4-security-foundations is relevant to router work).
- Pinned source: `contracts/lib/v4-core` is the authoritative Uniswap code for this project.

### MCP

No MCP servers are configured for this project on the development machine. Do not assume any. Claude Code sessions may expose environment-specific MCP tools (artifact publishing, document tools); they are not part of the engineering workflow and must not be required by any task.

## 19. Environment notes

- The repository lives on the Windows filesystem (`/mnt/c/...` from WSL). Builds are slower there; `via_ir` compiles of v4-core take minutes. Do not move the repository.
- Line endings are normalized to LF by `.gitattributes`. If `git status` shows every file modified after a Windows checkout, run `git add --renormalize` only on files you intend to commit, one at a time.
- Fork tests need `SEPOLIA_RPC_URL`. The public endpoint above works without a key.

## 20. Reporting completed work

At the end of a session, report (in the handoff entry and to the maintainer):

- tasks moved and their new status;
- commits (hash and message), one per file;
- tests run, exact commands, pass/fail counts;
- anything left failing or unverified, stated plainly;
- the next task and who should take it.
