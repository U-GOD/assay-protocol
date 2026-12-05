# Assay frontend: status

Single source of truth for frontend progress. Protocol status stays in `docs/STATUS.md`. Read this file, then `IMPLEMENTATION_PLAN.md` (milestones and acceptance), `SDK_BOUNDARY.md` (what the console may and may not do), `DESIGN_SYSTEM.md`, `ARCHITECTURE.md` and `ROUTES.md`.

## Current state

| Milestone | State | Notes |
|---|---|---|
| Stage 1 and 2 documents | Done | Approved 2026-12-05 |
| Stage 3 plan | Done | `IMPLEMENTATION_PLAN.md`, `SDK_BOUNDARY.md` |
| F1 Workspace and console foundation | DONE (Claude Code, 2026-12-05) | All five acceptance items met; see F1 evidence |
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

## F1 evidence (2026-12-05)

| Check | Command (from `console/`) | Result |
|---|---|---|
| Typecheck | `pnpm typecheck` | Pass, no output |
| Unit tests | `pnpm test` | 8 of 8 pass (`tests/unit/presentation.test.ts`) |
| Build | `pnpm build` | Pass; `/`, `/app`, `/docs` prerendered static |
| End to end | `LD_LIBRARY_PATH=$HOME/.cache/assay-chromium-libs/root/usr/lib/x86_64-linux-gnu pnpm e2e` | 24 of 24 pass: 3 routes, 4 viewports (1440, 768, 390, 320), 2 themes; no overflow, no console errors, no axe WCAG 2.2 AA violations, skip link first, one `h1` |
| Visual inspection | screenshots in `console/screens/` (ignored) | Five findings, all fixed: envelope label crossed by a marker stem (moved to an HTML legend); figure text about 7 px on phones (enlarged below 640 px); "Open the app" wrapped at 390 px (nowrap; header nav link hidden below 480 px, still in hero and footer); docs header overflow of 60 px at 320 px (section label hidden below 400 px); Markdown table not rendered by plain MDX (HTML table, no new plugin) |
| Fonts | inspection of `.next` output | Self-hosted by `next/font`; no reference to Google servers in the build; 4 latin WOFF2 files preloaded, other subsets loaded on demand by `unicode-range`; Arial fallback faces with `size-adjust` and ascent and descent overrides (no layout shift). All three families are SIL Open Font License 1.1 |

Data source for every F1 screen: static content and example values labeled as such. No chain access.

**Local browser libraries.** The cached Playwright Chromium (revision 1255, matching `@playwright/test` 1.65.1) needs `libnspr4`, `libnss3` and `libasound2`, which this WSL image lacks. They were fetched without root (`apt-get download libnspr4 libnss3 libasound2t64`) and extracted with `dpkg-deb -x` into `~/.cache/assay-chromium-libs/root`; no system change. Use the `LD_LIBRARY_PATH` prefix shown above. On a machine with these libraries, plain `pnpm e2e` works.

## Known issues and open points

- At 390 px the "Bound, 30 bp below" and "Baseline" labels in the hero figure sit close together without overlapping. Revisit when F3 finalizes the figure.
- `Readout` and `Address` primitives are deferred to F5, where they first have data to show; F1 built the others.
- The documentation sidebar is open by default on narrow screens; with more pages (F4) it should start closed.

- The prototype renders found four fixes, applied in the tokens: faint grey is not used for text; control borders get a token; dark code blocks get a border; the network indicator is neutral.
- `eth_simulateV1` availability is to be checked in F6 and F7 (`ARCHITECTURE.md` section 9).
- The hero numbers are example values and are labeled as such.

## Handoff

### 2026-12-05, Claude Code (approval, plan, F1)

- **Completed**: `IMPLEMENTATION_PLAN.md`, `SDK_BOUNDARY.md`; Stage 2 documents revised for `console/` and the boundary; F1 complete (evidence above), committed one file per commit, not pushed.
- **Next**: F2, `contracts/script/DevStack.s.sol` and `docs/frontend/DEVSTACK.md`, as specified in `IMPLEMENTATION_PLAN.md`. F3 (public site) can proceed in parallel on example values.
- **Resume**: `git log --oneline -40`; read this file; `pnpm install` at the root; `pnpm --filter console dev` (port 3100).
