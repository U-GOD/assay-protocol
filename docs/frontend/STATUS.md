# Assay frontend: status

Single source of truth for frontend progress. Protocol status stays in `docs/STATUS.md`. Read this file, then `PRODUCT_BRIEF.md`, `FEATURE_MATRIX.md`, `DESIGN_SYSTEM.md`, `ARCHITECTURE.md` and `ROUTES.md` before frontend work.

## Current state

| Stage | Deliverables | State |
|---|---|---|
| 1. Research and product understanding | `PRODUCT_BRIEF.md`, `TOOLING.md`, `FEATURE_MATRIX.md` | Done 2026-12-05 |
| 2. Architecture and design system | `ARCHITECTURE.md`, `DESIGN_SYSTEM.md`, `ROUTES.md`, `prototypes/palette-study.html` with three renders | Proposed 2026-12-05; awaiting approval |
| 3. Implementation plan | `IMPLEMENTATION_PLAN.md` | Not started; waits for the decisions below |
| 4 to 8. Foundation, site, application, documentation, validation | | Not started |

No frontend code exists. No dependencies were installed. No contract, script or deployment file was changed.

## Decisions needed from the maintainer

| ID | Decision | Recommendation | Where |
|---|---|---|---|
| DS-1 | Approve the design direction: palette A (light) with C (dark), Schibsted Grotesk, IBM Plex Sans and IBM Plex Mono | Approve | `DESIGN_SYSTEM.md` sections 1 to 5 |
| FD-1 | Build the integration layer in `sdk/` (parts of M4.2, currently Cursor's and not started) | Reassign those parts to Claude Code | `FEATURE_MATRIX.md` section 4 |
| FD-2 | Frontend folder name: `web/` (needs decision entry D-026) or the already allowed `console/` | `web/` | `FEATURE_MATRIX.md` section 4 |
| FD-3 | Local stack script `contracts/script/DevStack.s.sol` (scripts only, no contract code) | Approve | `ARCHITECTURE.md` section 7 |
| FD-4 | Operator screens as `/app/operate`, after the trader journeys | Approve | `ROUTES.md` section 2 |
| FT-1 | Install `addyosmani/web-quality-skills` (and optionally `uniswap/uniswap-ai@viem-integration`) at user level | Optional | `TOOLING.md` section 8 |
| FT-2 | Playwright MCP | Not now | `TOOLING.md` section 8 |

## Known issues and open points

- The prototype is desktop-only and is not product code. Its renders found four fixes, already applied in the tokens: faint grey is not used for text; control borders get their own token; dark code blocks get a border; the network indicator uses neutral, not the active green.
- `eth_simulateV1` support must be checked on Anvil and on the chosen Sepolia RPC before the swap preview is built (`ARCHITECTURE.md` section 9).
- The hero numbers are example values, labeled as such. The live product must never show them as data.

## Handoff

### 2026-12-05, Claude Code (frontend stages 1 and 2)

- **Completed**: the Stage 1 and Stage 2 documents listed above, the palette study and its three renders.
- **Verified against**: `contracts/src` interfaces (events, errors, structs), plan sections 1 to 6, decisions D-001 to D-025, `docs/OPERATORS.md`.
- **Findings that shape the build**:
  - there is no on-chain hook enumeration;
  - there is no on-chain quote view;
  - there is no SDK, no deployment and no local stack;
  - ENS exists only on Sepolia.
- **Tests**: none apply yet. Renders were produced with headless Edge (command in `DESIGN_SYSTEM.md` section 3) and inspected.
- **Next task**: after DS-1 and FD-1 to FD-3 are answered, write `docs/frontend/IMPLEMENTATION_PLAN.md` (Stage 3) with these milestones:
  - F1, workspace and foundation;
  - F2, local stack;
  - F3, SDK integration layer;
  - F4, public site;
  - F5, application read paths;
  - F6, guarded swap;
  - F7, documentation;
  - F8, validation;
  - F9, operator screens.
- **Resume**: `git log --oneline -12`, then read this file.
