# Assay frontend: tooling assessment

Status: Stage 1 deliverable, 2026-12-05. Checked on the primary development machine (WSL, Ubuntu). Nothing was installed and no global configuration was changed during this assessment.

## 1. Summary

The work can proceed with what is already on the machine:
- Node 26 and pnpm for the frontend packages;
- Foundry for ABIs and a local chain;
- headless Microsoft Edge for rendering and screenshots;
- the design and quality guidance read below.

Three additions are worth approving: the project-level test dependencies in section 5, and two optional user-level skills (section 6).

## 2. Already available

| Tool | What it does | Use on this project | Notes |
|---|---|---|---|
| Node 26.13.0, pnpm 12.16.1 | Runtime and package manager | Frontend workspace | Matches `AGENTS.md` section 10 (pnpm, strict TypeScript, ESM, viem, vitest). |
| Foundry 1.9.0 (`forge`, `cast`, `anvil`) | Build, local chain, scripts | ABIs from `contracts/out`, local Anvil stack, fork of Sepolia | Already the project toolchain. |
| Microsoft Edge (Windows), headless | Renders a page and saves a screenshot | Visual review of prototypes and pages before Playwright exists in the workspace | Verified: `msedge.exe --headless=new --screenshot=... --window-size=W,H file:///...` from WSL writes a PNG. No install. |
| Playwright Chromium 1255 and headless shell | Browser binaries in `~/.cache/ms-playwright` | Browser tests once `@playwright/test` is a dev dependency | The npm package is not installed; the binaries are reused if the pinned Playwright version matches. |
| `frontend-design` skill (official Anthropic plugin, in the local marketplace clone, not installed) | Design direction and self-critique guidance | Read directly and applied in `DESIGN_SYSTEM.md` | Same content as `anthropics/skills@frontend-design` in the public registry. Reading it gives the full value; installing adds nothing for this project. |
| HackathonOS `frontend-evidence` skill | Browser evidence rules: four viewports, no overflow, no console errors, real data, labeled simulations | Visual QA and acceptance in every frontend milestone | Named by the plan for the console milestone (M5.5). Binding for this work. |
| Claude Code session skills: `dataviz`, `artifact-design`, `artifact-diagramming`, `run`, `code-review`, `simplify` | Chart rules, page design checks, diagrams, launching an app, review | `dataviz` for any chart or stat tile; `artifact-diagramming` for the architecture diagram; `run` for driving the app; `code-review` before milestones close | Available in Claude Code sessions only; other agents follow the written design system instead. |
| `find-skills` (`~/.agents/skills`) | Searches the open skills registry (`npx skills find`) | Used for this assessment | Search only; network access, no account. |

## 3. Investigated, not available in this session

| Tool | Status | Consequence |
|---|---|---|
| Built-in browser and Claude in Chrome (interactive browser control) | Their skills are listed, but no browser tools are connected in this session | Use headless Edge now and Playwright later. |
| MCP servers for the project | None configured (`AGENTS.md` section 18) | No task may depend on one. |
| `claude-artifacts`, Claude Docs (session MCP tools) | Connected, but `CLAUDE.md` forbids publishing repository content externally without the maintainer's request | Not used. Prototypes stay in the repository. |

## 4. External skills found in the registry

Search terms: "frontend design", "accessibility", "web3 frontend", "viem wagmi".

| Candidate | What it is | Assessment |
|---|---|---|
| `anthropics/skills@frontend-design` | Same as the local official plugin skill | Already applied (section 2). |
| `addyosmani/web-quality-skills` (`accessibility`, plus performance and quality skills) | WCAG 2.2 audit workflow: automated checks (axe or Lighthouse), then accessibility-tree and keyboard checks | **Recommended (optional).** Reputable author; the workflow matches the accessibility gates in `DESIGN_SYSTEM.md`. User-level install: `npx skills add addyosmani/web-quality-skills`. |
| `uniswap/uniswap-ai@viem-integration` | Uniswap's official viem guidance | **Recommended (optional)** for the integration layer. `AGENTS.md` already names `Uniswap/uniswap-ai` as an approved reference. |
| `leonxlnx/taste-skill`, `pbakaus/impeccable`, other "frontend-design" variants | Style prompts | Not recommended: they duplicate the official skill and push generic aesthetics. |
| `*/web3-frontend`, `*/wallet-integration` | Generic dApp templates, very low use | Not recommended: unvetted, and they assume RainbowKit-style stacks that this product does not need. |

## 5. Project dependencies to add (in the frontend workspace, pinned)

These are normal development dependencies of the new package, added in the foundation milestone with a reason in each commit. They need no account or credentials.

| Package | Purpose |
|---|---|
| `@playwright/test` | End-to-end tests and screenshots at desktop, tablet, 390 px and 320 px |
| `@axe-core/playwright` | Automated accessibility checks inside the end-to-end tests |
| `vitest`, `@testing-library/react`, `jsdom` | Unit and component tests (vitest is the project standard) |
| `@wagmi/cli` (or a small script) | ABI generation from `contracts/out` |

## 6. MCP integrations considered

| Integration | What it does | Assessment |
|---|---|---|
| Playwright MCP (`@playwright/mcp`, official marketplace) | Lets the agent drive a real browser interactively | Optional. The marketplace entry runs `@latest`, which is unpinned. Pinned `@playwright/test` scripts give reproducible evidence without it. Do not add without approval. |
| Context7 (official marketplace) | Fetches current library documentation (Next.js, wagmi, viem) | Optional. External service; a free tier exists, but higher limits need an API key. Useful only if library APIs change under us. |
| TypeScript LSP plugin | Type diagnostics in the agent | Not needed: `tsc --noEmit` in the build gives the same result. |

## 7. Not recommended

- Component kits that impose a look (shadcn presets, RainbowKit, ConnectKit, Web3Modal): they produce the generic dApp appearance the brief rules out, and WalletConnect-based modals need a project ID (a credential). Wallet connection uses wagmi's injected connector (EIP-6963 discovery) with our own interface. WalletConnect can be added later if the maintainer provides a project ID.
- Lighthouse CLI as a gate: heavy, and redundant with axe plus manual checks. Use it only for a final performance pass, if wanted.
- Global installs of any tool (`AGENTS.md` section 16).

## 8. Decision for the maintainer

| ID | Question | Recommendation |
|---|---|---|
| FT-1 | Install the two optional skills (section 4) at user level | Yes for `web-quality-skills`; optional for `viem-integration`. |
| FT-2 | Add Playwright MCP | No for now; revisit if interactive debugging becomes a bottleneck. |
