# Assay frontend: design system

Status: Stage 2 proposal, 2026-12-05. Awaiting the maintainer's approval (decision DS-1 in `STATUS.md`). Evidence: `prototypes/palette-study.html`, rendered in all three palettes (section 3).

## 1. Direction

**Concept: the assay office.** An assay office tests precious metal and strikes a hallmark on what passes. Assay's own vocabulary already comes from that world: assay, hallmark, bond. The visual language follows it. It should look like a measuring instrument and a test certificate: exact, quiet and legible. It should not look like a trading terminal or a marketing site.

Three ideas carry the identity:

1. **Declared and measured never look the same.**
   - A declaration (the hallmark) is always drawn as an outlined *mark*: a ruled cartouche with its fields separated by hairlines.
   - A measurement (baseline, bound, actual) is always a *readout*: tabular monospace figures in a table row with their source named.
   - The interface therefore shows the core honesty rule at a glance: a hallmark is a claim, and a readout is evidence.
2. **The measurement scale is the signature graphic.** One horizontal axis shows four things:
   - the baseline;
   - the bound;
   - the declared envelope between them;
   - the delivered amount.

   It appears in the hero, on the swap result and in the documentation, always drawn from real numbers or from real formulas with labeled example inputs.
3. **Outcomes are named precisely.** Executed, violation recorded, violation measured but not recorded, non-conforming, refused before the swap. Each has its own color role and wording, and a revert is never styled as a violation.

What we spend boldness on: the scale graphic and the headline type. Everything else stays disciplined.

Explicitly avoided:
- gradients;
- glow and neon;
- glass panels;
- stacks of identical rounded cards;
- pill badges;
- emoji;
- decorative icons;
- fake charts and decorative statistics;
- all-caps eyebrow labels;
- middle-dot meta strings;
- arrows appended to links;
- em dashes in copy.

The `frontend-design` guidance notes that a cream background with a serif display and a clay accent is a common tell of generated design. The brief asks for ivory, so this system keeps ivory but pairs it with a verdigris accent and a grotesk display, not a serif and clay.

## 2. Palette comparison

All three palettes use the same type, layout and content, so only color varies. Contrast is the minimum of the ratio against the page background and the surface.

| | A. Ivory and verdigris | B. Graphite and petrol | C. Basalt and patina |
|---|---|---|---|
| Character | Warm paper, ink, oxidized-copper teal. Reads as a certificate or instrument. | Cool grey paper, graphite, petrol blue. Reads as enterprise fintech. | Near-black stone, bone text, soft patina. Reads as a terminal. |
| Fit with the subject | Strong: verdigris is the patina of assayed metal; ivory is the paper of a test certificate. | Neutral: correct but interchangeable with many products. | Good for long technical reading at night; as a primary look it drifts toward the generic crypto dashboard. |
| Body text (ink / secondary / slate) | 16.2 / 9.5 / 5.4 | 15.2 / 9.2 / 5.5 | 13.7 / 9.5 / 6.3 |
| Accent text, primary button | 5.8, 6.4 | 6.6, 7.4 | 6.9, 7.5 |
| Success / warning / error text | 5.9 / 5.4 / 6.1 | 5.8 / 5.2 / 6.0 | 7.6 / 7.7 / 5.9 |
| Problems found in the render | "Faint" grey 2.9:1 (not usable for text); control borders 1.9:1 | Same | Code block indistinguishable from page (1.05:1); faint grey 3.7:1 |

**Recommendation: A as the light theme, C as its dark theme.** They share the accent hue (verdigris and patina), so one identity survives the theme switch. B is a sound fallback if the maintainer wants a cooler product. The renders showed these fixes, which the tokens below include:
- "faint" is restricted to non-text decoration;
- a dedicated control border at 3:1 or better;
- a ruled border on dark code blocks;
- the network indicator uses a neutral color, not the "active" green.

Dark mode is justified for the documentation (long reading) and the application (people work in it for long sessions). The public site defaults to light. Both themes follow `prefers-color-scheme`, with a manual switch in the app and documentation.

## 3. Rendered evidence

| File | Command |
|---|---|
| `prototypes/palette-study.html` | Open with `#a`, `#b` or `#c` in any browser. |
| `prototypes/palette-a.png`, `palette-b.png`, `palette-c.png` | `msedge.exe --headless=new --disable-gpu --hide-scrollbars --virtual-time-budget=8000 --window-size=1440,2480 --screenshot=<png> "file:///<path>/palette-study.html#a"` |

Data source: example values computed with the D-003 formula (baseline 0.81342716, 30 bp, bound 0.81098688). The prototype labels them "Example values, not live data". The prototype is not responsive and is not product code; responsive behavior is validated in the foundation milestone.

## 4. Color tokens

Components use only these semantic tokens. No component defines its own colors.

| Token | Light (A) | Dark (C) | Use |
|---|---|---|---|
| `--bg` | `#f6f4ee` | `#111416` | Page background |
| `--surface` | `#fbfaf7` | `#171b1e` | Panels, inputs, table areas that need separation |
| `--sunken` | `#efece4` | `#0c0e10` | Inline code, selected navigation item, frame separators |
| `--ink` | `#15181c` | `#e8e4da` | Headings, primary text, the hallmark outline |
| `--ink-2` | `#3a4048` | `#c4c0b6` | Body paragraphs |
| `--slate` | `#5c6570` | `#969ca2` | Secondary text, labels, axis labels, sources |
| `--faint` | `#8a9099` | `#6e757c` | Decoration only (minor ticks, disabled icons). Never text. |
| `--rule` | `#dcd8cd` | `#2a3034` | Hairlines between rows and sections |
| `--rule-strong` | `#b9b4a7` | `#434b51` | Table header rules, hallmark field separators |
| `--control` | `#857f71` | `#6b737a` | Borders of inputs and secondary buttons (3.6:1 and 3.8:1) |
| `--accent` | `#0d6a65` | `#6fb0a3` | Links, primary actions, focus ring, bound line |
| `--accent-ink` | `#ffffff` | `#0c1412` | Text on accent |
| `--accent-weak` | `#d9ebe8` | `#1d2f2c` | Selected rows, active filters |
| `--envelope` | `rgba(13,106,101,.12)` | `rgba(111,176,163,.16)` | The declared envelope area in the scale graphic only |
| `--ok`, `--ok-weak` | `#2c6a3c`, `#e1eedf` | `#7fb98d`, `#1b2a1f` | Executed within the envelope; Active |
| `--bad`, `--bad-weak` | `#a13a29`, `#f5e1dc` | `#e07a68`, `#33201c` | Violation recorded; Suspended; Revoked |
| `--warn`, `--warn-weak` | `#8a5a00`, `#f4e8cf` | `#d6a54a`, `#2c2416` | Non-conforming, refused, pending loosening, measurement limits |
| `--neutral` | `#5c6570` | `#969ca2` | Registered, network status, informational |
| `--code-bg`, `--code-ink`, `--code-rule` | `#1b1e22`, `#e6e2d8`, `#1b1e22` | `#0b0d0f`, `#e6e2d8`, `#2a3034` | Code blocks (dark in both themes) |

Outcome mapping (binding):

| Outcome | Role | Wording |
|---|---|---|
| `Executed` | `--ok` | "Executed within the hallmark" |
| `ViolationRecorded` with `ViolationDetected` | `--bad` | "Violation recorded" |
| `ViolationRecordingFailed` | `--bad` outline, not fill | "Violation measured, not recorded" |
| `NonConforming(reason)`, CurveMeter errors | `--warn` | "Not measured: <reason>. Nothing was recorded." |
| `HookNotGuardable`, `LimitNotMet`, `DeadlineExpired`, other pre-checks | `--warn` | "Refused before the swap: <reason>" |
| Wallet rejection, RPC failure | `--neutral` | Plain description, no protocol meaning |

Charts follow the `dataviz` skill rules. The only planned graphic encodings are:
- the measurement scale;
- possibly a strikes indicator, which is three ruled cells, not a chart.

## 5. Typography

| Role | Typeface | Why |
|---|---|---|
| Display and headings | Schibsted Grotesk 500 to 700 | A sturdy news grotesk with firm, slightly condensed forms. It has authority without the default look of Inter or Geist. |
| Body and interface | IBM Plex Sans 400 to 600 | Very legible at small sizes; designed with Plex Mono, so text and figures sit together. |
| Data, code, addresses, amounts | IBM Plex Mono 400 to 500 | Clear distinction of 0/O and 1/l/I, good hex rendering, tabular by design. |

All three are under the SIL Open Font License, self-hosted through the framework's font loader (no runtime request to Google). All numbers in tables and readouts use `font-variant-numeric: tabular-nums`.

Scale (desktop, then mobile below 640 px):

| Token | Size / line height | Weight | Use |
|---|---|---|---|
| `display` | 56 / 1.04, mobile 38 / 1.08 | 600, tracking -0.025em | Landing headline only |
| `h1` | 38 / 1.12, mobile 30 | 600 | Page titles (documentation, site pages) |
| `h1-app` | 32 / 1.15, mobile 26 | 600 | Application page titles |
| `h2` | 24 / 1.25, mobile 21 | 600 | Sections |
| `h3` | 18 / 1.35 | 600 | Sub-sections, panel titles |
| `lede` | 19 / 1.55, mobile 17 | 400 | Introductory paragraphs |
| `body` | 16 / 1.55 | 400 | Text; documentation paragraphs max 68ch |
| `small` | 14 / 1.5 | 400 or 500 | Tables, labels, navigation |
| `caption` | 13 / 1.45 | 400 | Sources, notes, figure captions |
| `mono` | 0.9em of context | 400 or 500 | Inline data and code; code blocks 14 / 1.65 |

Rules:
- Sentence case everywhere.
- No all-caps labels.
- No accenting one word in a headline.
- Monospace is for data and code, never for decorative labels.

## 6. Space, size, shape, depth, motion

- **Spacing** on a 4 px base: `4, 8, 12, 16, 24, 32, 48, 64, 96`. Section rhythm on the site is 96 desktop and 64 mobile. Panels use 20 to 24.
- **Containers**:
  - site: 1240 px with 48 px gutters (16 px on phones);
  - application: 1320 px;
  - documentation: three columns of 250, at most 720 and 220 px, collapsing to one column below 960 px.
- **Radius**: `2` for the hallmark mark and small markers; `4` for controls, panels and code blocks; `0` for tables and page sections. Nothing larger.
- **Borders before shadows.** One shadow exists, for floating layers only (menus, dialogs, the search palette): `0 8px 24px rgba(21,24,28,.14)`.
- **Motion**: `120ms ease-out` for state changes (hover, press, toggles), `200ms ease-out` for panels and dialogs. The scale graphic may animate the delivered marker once, when a result arrives, to show where the measurement landed. Under `prefers-reduced-motion: reduce` every transition and animation is removed.
- **Breakpoints**: 640, 960 and 1280 px; minimum supported width 320 px.

## 7. Components and patterns

| Pattern | Rules |
|---|---|
| Hallmark mark | Outlined, `--ink` 1.5 px, radius 2. Fields: version, LP fee maximum, `0 to 1` and `1 to 0` maximum extra cost in basis points. A pending loosening is a second mark in `--warn` with its ETA. It never uses a fill. |
| Readout table | Columns: quantity, source, value. Values in Plex Mono, tabular, right-aligned, with units in the header. The source column states where each number came from (CurveMeter, the hallmark, the swap, the D-003 formula). |
| Measurement scale | Axis in `--ink`, baseline solid `--ink`, bound dashed `--accent`, envelope `--envelope`, delivered marker `--ok` circle or `--bad` square. A text equivalent for every value. Implemented as accessible SVG with `role="img"` and a full description. |
| Status | A 9 px square in the status color followed by the word. Never color alone; never a pill. |
| Identity line | Name, canonical-check result, hook address (with permission bits decoded on demand), operator. A name is never shown without its address (plan 2.6, D-019). |
| Addresses and hashes | Mono, truncated `0x1234…abcd` (the last four hex digits carry the hook permission bits). Full value on focus or hover, with a copy button and an explorer link only on networks that have one. |
| Outcome panel | Left rule in the outcome color, title from the outcome mapping, one plain sentence of consequence, then the readout table and the facts (tokens moved, bounty recipient, bond). |
| Callouts | Two kinds only: "Not a violation" (warn) and "Limitation" (neutral). Left rule or tinted background; no icons. |
| Tables | Hairline rows, a stronger header rule, no zebra striping, no card wrapper. Sortable columns show the sort state in text. |
| Navigation | Site: four links plus one primary action. App: Overview, Hooks, Swap, Activity, Reviews; network and account at the right. Documentation: product switcher, search, left sidebar, right table of contents. |
| Empty states | Say what is missing and what to do. For example: "No hooks are registered on this network yet. Hooks appear here after their operator calls register." No illustrations. |
| Loading | Skeleton rows in table layouts; text "Reading the registry" for longer reads. No spinners on whole pages. |
| Focus | 2 px `--accent` outline with 2 px offset on every interactive element. Never removed. |

## 8. Copy rules

- Plain verbs and sentence case. A button says what happens: "Simulate swap", "Approve USDC", "Execute guarded swap", "Settle bond", "Claim bounty".
- No em dashes, no emoji, no exclamation marks, no superlatives.
- Never claim more than the contracts do (`PRODUCT_BRIEF.md` section 3). Phrases that must not appear: "safe hook", "verified hook", "audited", "insured", "guaranteed execution", "protects all swaps".
- Examples are labeled "Example values" wherever they appear.

## 9. Accessibility requirements (WCAG 2.2 AA)

- **Contrast**: text at least 4.5:1, or 3:1 at 24 px and above. Control borders and focus indicators at least 3:1. Verified for both themes (section 2).
- **Keyboard**:
  - every action is reachable by keyboard, in a logical order;
  - documentation search opens with `/` and closes with `Escape`;
  - dialogs trap focus and restore it when they close.
- **Semantics**: landmarks (`header`, `nav`, `main`, `aside`, `footer`), one `h1` per page, real tables with header cells, form labels bound to their inputs, `aria-live="polite"` for transaction progress and results.
- **Color is never the only signal.** Status always has a word, and outcomes always have a title.
- **Target size** at least 24 by 24 px (WCAG 2.5.8). Primary controls are 40 px high.
- **Reduced motion and zoom**: reduced motion is respected. Text zooms to 200% and reflows at 320 px without horizontal scrolling of the page; wide tables scroll inside their own container.
- **Testing**: automated axe checks in the end-to-end suite, plus manual keyboard and screen-reader passes on the critical journeys (`TOOLING.md`).
