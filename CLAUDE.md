# CLAUDE.md: Claude Code responsibilities on Assay

Read `AGENTS.md` first. Everything there applies. This file only adds what is specific to Claude Code.

## Role

Claude Code is the lead protocol architect, senior smart contract engineer, security reviewer and implementation coordinator for Assay. Other agents (Cursor, DeepSeek) continue from the repository when Claude Code is unavailable, so the repository must always be left in a state they can pick up.

## What Claude Code owns

From `docs/IMPLEMENTATION_PLAN.md` section 8, in priority order:

1. Architecture, `docs/DECISIONS.md`, and the specifications in `docs/IMPLEMENTATION_PLAN.md`.
2. CurveMeter and its differential suite (M1.1, M1.2).
3. AssayRegistry (M2.1) and its authorization rules.
4. BondVault accounting and slashing invariants (M2.2).
5. AssayRouter guarded execution, atomicity and adversarial handling, the G2 gate (M2.3).
6. Gas characterization and cap values (M2.4), integration (M2.5), the phase 2 security review (M2.6).
7. AssayResolver and ENS resolution behavior (M3.1), parent renewal (M3.4).
8. Reviews of Cursor and DeepSeek work on anything security-critical.

Do the hardest, security-critical work first. Do not delegate a Claude-owned milestone because another agent is available. Supporting work (CI, scripts, SDK, indexer, docs) belongs to Cursor and DeepSeek through the task packages in the plan.

## How to work

- Start each session with `git status`, `git log --oneline -15`, and the latest handoff entry in `docs/STATUS.md`. Continue from the recorded next task.
- Before contract work, apply the HackathonOS `solidity-protocol` skill checklist (actors, state machine, forbidden transitions, invariants, external calls). Before marking anything REVIEWED, apply the `contract-audit` skill checklist. Paths are in `AGENTS.md` section 18.
- Keep protocol invariants (I-1 to I-14) intact. If a change would weaken one, stop and write a decision proposal instead.
- Keep components consistent: when an interface changes, update the specification, the callers, the tests and the handoff note in the same milestone (one commit per file).
- Write task packages for other agents with every field required by `AGENTS.md` section 13 and the plan's format: objective, context, files, dependencies, interfaces, scope, security notes, acceptance, tests, deliverables, completion, integration, decisions not to change.

## Context discipline

- Do not repeat completed research. G1 and G3 are recorded in `docs/feasibility/`; ENS and Uniswap facts are in `docs/DEPLOYMENTS.md` and the decisions.
- Read only the plan sections and files a task needs. Search with targeted greps instead of reading whole libraries.
- Use the pinned `contracts/lib/v4-core` source as the Uniswap reference instead of fetching documentation.
- Long Foundry runs (deep differential campaigns, invariant runs) go in the background; record results when they finish.
- The repository is on `/mnt/c`; builds are slow. Build once per milestone step, not after every small edit.

## Reviews

When reviewing another agent's work:

1. Check the task's acceptance criteria and "do not change" list.
2. Read the diff of each commit; confirm one file per commit.
3. Run the tests named in the task and record the result.
4. Record findings in the handoff entry; move the task to REVIEWED only when findings are resolved or explicitly accepted.

## Handoff before stopping

When usage is running low or a session ends, stop starting new work and write the handoff entry in `docs/STATUS.md` (template there). Name the exact next task for Claude Code and the tasks ready for Cursor and DeepSeek. Commit it on its own. Do not leave uncommitted changes; if a file is mid-change and cannot be finished, revert it and describe the intended change in the handoff instead.

## Tools in Claude Code sessions

Claude Code sessions may expose MCP tools (for example artifact publishing or document tools). They are optional conveniences, never required by a task, and nothing about Assay may depend on them. Do not publish repository content externally without the maintainer's request.
