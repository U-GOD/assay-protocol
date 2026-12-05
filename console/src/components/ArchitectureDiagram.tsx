import { useId } from "react";
import styles from "./ArchitectureDiagram.module.css";

interface Box {
  x: number;
  y: number;
  w: number;
  h: number;
  title: string;
  sub: string;
  assay: boolean;
}

// Components and calls from docs/IMPLEMENTATION_PLAN.md sections 2.1 to 2.3. CurveMeter is an internal library of
// AssayRouter, so it is drawn inside the router rather than as a separate contract.
const boxes: Box[] = [
  { x: 20, y: 40, w: 150, h: 56, title: "Trader or agent", sub: "untrusted", assay: false },
  { x: 290, y: 30, w: 200, h: 76, title: "AssayRouter", sub: "CurveMeter inside (library)", assay: true },
  { x: 590, y: 40, w: 150, h: 56, title: "PoolManager", sub: "Uniswap v4", assay: false },
  { x: 590, y: 170, w: 150, h: 56, title: "Hook", sub: "measured, untrusted", assay: false },
  { x: 20, y: 200, w: 150, h: 56, title: "Hook operator", sub: "untrusted", assay: false },
  { x: 290, y: 190, w: 200, h: 76, title: "AssayRegistry", sub: "owns the assay.eth name", assay: true },
  { x: 290, y: 350, w: 200, h: 66, title: "BondVault", sub: "native ETH bonds", assay: true },
  { x: 590, y: 300, w: 150, h: 56, title: "AssayResolver", sub: "computed records", assay: true },
  { x: 590, y: 390, w: 150, h: 56, title: "Review resolver", sub: "ENS, informational", assay: false },
];

interface Edge {
  d: string;
  label: string;
  lx: number;
  ly: number;
  anchor: "start" | "middle" | "end";
}

const edges: Edge[] = [
  { d: "M170 68 H284", label: "guarded swap", lx: 230, ly: 58, anchor: "middle" },
  { d: "M490 68 H584", label: "unlock, swap", lx: 540, ly: 58, anchor: "middle" },
  { d: "M665 96 V164", label: "callbacks", lx: 673, ly: 135, anchor: "start" },
  { d: "M390 106 V184", label: "guardView, recordViolation", lx: 398, ly: 150, anchor: "start" },
  { d: "M390 266 V344", label: "isBonded, freeze", lx: 398, ly: 310, anchor: "start" },
  { d: "M170 228 H284", label: "register, hallmark", lx: 230, ly: 218, anchor: "middle" },
  { d: "M95 256 V383 H284", label: "bond, unbond", lx: 190, ly: 375, anchor: "middle" },
  { d: "M590 328 H545 V240 H496", label: "reads", lx: 552, ly: 290, anchor: "start" },
  { d: "M665 356 V384", label: "review keys", lx: 673, ly: 375, anchor: "start" },
];

const description =
  "A trader or agent sends a guarded swap to AssayRouter. AssayRouter contains CurveMeter, which computes the " +
  "baseline from PoolManager state. AssayRouter asks AssayRegistry whether the hook is guardable, runs the swap " +
  "through the Uniswap v4 PoolManager, which calls the hook, and reports a violation to AssayRegistry. " +
  "AssayRegistry asks BondVault whether the hook is bonded and freezes the bond on a violation. The hook operator " +
  "registers the hook and its hallmark with AssayRegistry and bonds with BondVault. AssayResolver reads " +
  "AssayRegistry to compute each hook's ENS records, and forwards review keys to the review resolver.";

/** System architecture. Assay contracts are outlined in the accent color; external parties in grey. */
export function ArchitectureDiagram() {
  const id = useId();
  const arrow = `${id}-arrow`;
  return (
    <figure className={styles.figure}>
      <div className={styles.scroll} role="region" aria-label="Architecture diagram, scrollable" tabIndex={0}>
        <svg viewBox="0 0 760 460" className={styles.svg} role="img" aria-labelledby={`${id}-t ${id}-d`}>
          <title id={`${id}-t`}>Assay architecture</title>
          <desc id={`${id}-d`}>{description}</desc>
          <defs>
            <marker id={arrow} viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
              <path d="M0 0 L10 5 L0 10 z" className={styles.head} />
            </marker>
          </defs>
          {edges.map((e) => (
            <g key={e.d}>
              <path d={e.d} className={styles.edge} markerEnd={`url(#${arrow})`} />
              <text x={e.lx} y={e.ly} textAnchor={e.anchor} className={styles.edgeLabel}>
                {e.label}
              </text>
            </g>
          ))}
          {boxes.map((b) => (
            <g key={b.title}>
              <rect x={b.x} y={b.y} width={b.w} height={b.h} rx={3} className={b.assay ? styles.assay : styles.external} />
              <text x={b.x + 12} y={b.y + 24} className={styles.title}>
                {b.title}
              </text>
              <text x={b.x + 12} y={b.y + 42} className={styles.sub}>
                {b.sub}
              </text>
            </g>
          ))}
        </svg>
      </div>
      <figcaption className={styles.caption}>
        <span className={styles.keyAssay} aria-hidden="true" /> Assay contracts
        <span className={styles.keyExternal} aria-hidden="true" /> External contracts and parties
      </figcaption>
    </figure>
  );
}
