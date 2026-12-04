# HackathonOS project context: Assay

This file lets the HackathonOS `hackathonos-project` skill run on this repository without duplicating documentation. The skill normally reads five files under `.hackathonos/`. Assay keeps a single source of truth instead; the mapping is:

| HackathonOS file | Assay source of truth |
|---|---|
| `.hackathonos/project-context.md` | this file, then `README.md` |
| `.hackathonos/architecture.md` | `docs/IMPLEMENTATION_PLAN.md` sections 1 to 6, and `docs/DECISIONS.md` |
| `.hackathonos/execution-plan.md` | `docs/IMPLEMENTATION_PLAN.md` sections 9 and 10; live state in `docs/STATUS.md` |
| `.hackathonos/selected-skills.md` | `AGENTS.md` section 18 (Skills) |
| `.hackathonos/selected-tools.md` | `AGENTS.md` section 18 (Verified tools, MCP) |

Do not create the other four files; they would drift from the documents above.

## Project summary

- Project: Assay. Measures Uniswap v4 hook behavior against declared bounds; ENSv2 identity and status for hooks; bonded, oracle-free violation records.
- Event targets: ETHGlobal, ENS "Best Integration of AI Agents with ENSv2" and Uniswap "Build with Uniswap" (non-continuity).
- Feasibility: G1 (CurveMeter exactness) and G3 (ENSv2 integration) passed with restrictions on 2026-12-03. Evidence in `docs/feasibility/`.
- Approval gates still in force: no live deployment, no real-value transaction, and no installation of global tools without the maintainer's approval. Pushing completed, tested milestones to `origin` is authorized.

## Loop

Follow the HackathonOS loop (acceptance test first, smallest change, run gates, update plan and evidence) with the Assay rules in `AGENTS.md`, in particular one file per commit (section 14) and status tracking in `docs/STATUS.md` (section 13).
