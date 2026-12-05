# Assay frontend: status

Single source of truth for frontend progress. Protocol status stays in `docs/STATUS.md`. Read this file, then `IMPLEMENTATION_PLAN.md` (milestones and acceptance), `SDK_BOUNDARY.md` (what the console may and may not do), `DESIGN_SYSTEM.md`, `ARCHITECTURE.md` and `ROUTES.md`.

## Current state

| Milestone | State | Notes |
|---|---|---|
| Stage 1 and 2 documents | Done | Approved 2026-12-05 |
| Stage 3 plan | Done | `IMPLEMENTATION_PLAN.md`, `SDK_BOUNDARY.md` |
| F1 Workspace and console foundation | IN PROGRESS (Claude Code, 2026-12-05) | See the handoff below |
| F2 Local stack | NOT STARTED | |
| F3 Public site | NOT STARTED | |
| F4 Documentation | NOT STARTED | |
| F5 Application read paths | NOT STARTED | Fixture adapter first |
| F6 Guarded swap | NOT STARTED | |
| F7 SDK integration | BLOCKED on M4.2 (Cursor) | |
| F8 Validation | NOT STARTED | |
| F9 Operator screens | NOT STARTED | |

## Approved decisions (2026-12-05)

| ID | Decision |
|---|---|
| DS-1 | Approved: palette A light, C dark; Schibsted Grotesk, IBM Plex Sans, IBM Plex Mono. Final only after rendered screens pass inspection. Verify font licensing, loading and fallbacks. |
| FD-1 | SDK stays with Cursor (M4.2). The console builds against `SDK_BOUNDARY.md`, may use labeled development fixtures, and must not duplicate protocol logic. |
| FD-2 | Frontend directory is `console/`. No `web/`. |
| FD-3 | Approved: `contracts/script/DevStack.s.sol`, real contracts and demonstration hooks, no production behavior changes, documented setup and reset. |
| FD-4 | Approved: trader screens first, operator screens at `/app/operate` later. |
| FT-1 | Approved for inspection and use: accessibility guidance from `addyosmani/web-quality-skills` (read, not installed). Tooling discovery closed. FT-2 (Playwright MCP) not adopted. |

Standing limits from the maintainer: no extra agents, no repeated design research, no unnecessary installs, no polling, no repeated full suites, no background processes, no deployment or broadcast, no production contract changes, no pushing, one file per commit.

## Known issues and open points

- The prototype renders found four fixes, applied in the tokens: faint grey is not used for text; control borders get a token; dark code blocks get a border; the network indicator is neutral.
- `eth_simulateV1` availability is to be checked in F6 and F7 (`ARCHITECTURE.md` section 9).
- The hero numbers are example values and are labeled as such.

## Handoff

### 2026-12-05, Claude Code (approval, plan, F1 start)

- **Completed**: `IMPLEMENTATION_PLAN.md`, `SDK_BOUNDARY.md`, this status update.
- **Next**: F1 as specified in `IMPLEMENTATION_PLAN.md`.
- **Resume**: `git log --oneline -20`; read this file; `pnpm install` at the root; `pnpm --filter console dev`.
