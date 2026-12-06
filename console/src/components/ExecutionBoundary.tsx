import { useId } from "react";
import { HallmarkMark, type HallmarkDisplay } from "./HallmarkMark";
import { labelAnchor, scaleX } from "./scale";
import styles from "./ExecutionBoundary.module.css";

interface ExecutionBoundaryProps {
  baseline: number;
  bound: number;
  steady: number;
  bait: number;
  steadyLabel: string;
  baitLabel: string;
  boundBps: number;
  pastBoundBps: number;
  hallmark: HallmarkDisplay;
  domain: readonly [number, number];
  ticks: readonly number[];
  trade: string;
  decimals: number;
}

const W = 680;
const H = 312;
const PLOT = [44, W - 44] as const;
const AXIS_Y = 226;
const TOP = 52;

/**
 * The hero instrument: a declared envelope, the hook-free baseline, the bound, and two measured results
 * from the local DevStack run. The CSS sweep is decorative; the values are repeated in text below the plot.
 * No protocol arithmetic happens here: positions only (components/scale.ts).
 */
export function ExecutionBoundary(props: ExecutionBoundaryProps) {
  const { baseline, bound, steady, bait, steadyLabel, baitLabel, boundBps, pastBoundBps, hallmark, domain, ticks, trade, decimals } = props;
  const id = useId();
  const x = (v: number) => scaleX(v, domain, PLOT);
  const xb = x(baseline);
  const xbound = x(bound);
  const xs = x(steady);
  const xbad = x(bait);
  const value = (v: number) => v.toFixed(decimals);
  const description =
    `A measured execution record. Baseline ${value(baseline)}. Bound ${value(bound)}, ${boundBps} basis points below. ` +
    `${steadyLabel} measured ${value(steady)}, inside the declared envelope. ` +
    `${baitLabel} measured ${value(bait)}, ${pastBoundBps} basis points past the bound, so the swap was undone.`;

  return (
    <figure className={styles.panel} aria-labelledby={`${id}-title`}>
      <div className={styles.topline}>
        <span className={styles.recordLabel}>Execution record / local Anvil</span>
        <span className={styles.measured}>
          <span className={styles.measuredDot} aria-hidden="true" />
          measured
        </span>
      </div>

      <div className={styles.heading}>
        <div>
          <h2 id={`${id}-title`} className={styles.title}>
            Declared envelope.<br />
            Measured result.
          </h2>
          <p className={styles.trade}>{trade}</p>
        </div>
        <div className={styles.declaration}>
          <span className={styles.declarationLabel}>Both hooks declare</span>
          <HallmarkMark hallmark={hallmark} />
        </div>
      </div>

      <div className={styles.plot}>
        <svg viewBox={`0 0 ${W} ${H}`} className={styles.svg} role="img" aria-labelledby={`${id}-t ${id}-d`}>
          <title id={`${id}-t`}>Execution boundary for one guarded swap</title>
          <desc id={`${id}-d`}>{description}</desc>
          <rect x={xbound} y={TOP} width={Math.max(0, xb - xbound)} height={AXIS_Y - TOP} className={styles.envelopeArea} />
          <text x={(xbound + xb) / 2} y={TOP - 28} textAnchor="middle" className={styles.envelopeLabel}>
            declared envelope
          </text>

          <line x1={PLOT[0]} x2={PLOT[1]} y1={AXIS_Y} y2={AXIS_Y} className={styles.axis} />
          {ticks.map((t) => (
            <g key={t}>
              <line x1={x(t)} x2={x(t)} y1={AXIS_Y} y2={AXIS_Y + 7} className={styles.tick} />
              <text x={x(t)} y={AXIS_Y + 28} textAnchor="middle" className={styles.tickLabel}>
                {t.toFixed(3)}
              </text>
            </g>
          ))}

          <line x1={xb} x2={xb} y1={TOP} y2={AXIS_Y} className={styles.baseline} />
          <text x={xb - 8} y={TOP + 26} textAnchor="end" className={styles.baselineLabel}>
            baseline
          </text>
          <line x1={xbound} x2={xbound} y1={TOP} y2={AXIS_Y} className={styles.bound} />
          <text x={xbound - 6} y={AXIS_Y - 20} textAnchor="end" className={styles.boundLabel}>
            bound, {boundBps} bp
          </text>

          <rect x={PLOT[0]} y={TOP} width="2" height={AXIS_Y - TOP} className={styles.sweep} aria-hidden="true" />

          <g className={styles.steadyMark}>
            <line x1={xs} x2={xs} y1={TOP + 38} y2={AXIS_Y} className={styles.stemOk} />
            <circle cx={xs} cy={AXIS_Y} r="7" className={styles.okDot} />
            <text x={xs + 13} y={AXIS_Y - 18} textAnchor={labelAnchor(xs, PLOT)} className={styles.markerTextOk}>
              {steadyLabel}
            </text>
          </g>

          <g className={styles.baitMark}>
            <line x1={xbad} x2={xbad} y1={TOP + 38} y2={AXIS_Y} className={styles.stemBad} />
            <rect x={xbad - 7} y={AXIS_Y - 7} width="14" height="14" className={styles.badDot} />
            <text x={xbad + 14} y={AXIS_Y - 18} textAnchor="start" className={styles.markerTextBad}>
              {baitLabel}
            </text>
            <g className={styles.undone}>
              <rect x={xbad + 12} y={AXIS_Y - 64} width="84" height="20" rx="3" className={styles.undoneBox} />
              <text x={xbad + 54} y={AXIS_Y - 50} textAnchor="middle" className={styles.undoneText}>
                swap undone
              </text>
            </g>
          </g>

          <text x={W / 2} y={H - 4} textAnchor="middle" className={styles.axisLabel}>
            DEMB the trader would receive
          </text>
        </svg>
      </div>

      <div className={styles.chartKey} aria-hidden="true">
        <span><i className={styles.keyBaseline} />Baseline</span>
        <span><i className={styles.keyBound} />Bound</span>
        <span><i className={styles.keySteady} />steady</span>
        <span><i className={styles.keyBait} />bait</span>
      </div>

      <div className={styles.rows}>
        <div className={styles.resultRow}>
          <span className={styles.resultName}>
            <span className={styles.okSquare} aria-hidden="true" />
            {steadyLabel}
          </span>
          <span className={styles.resultValue}>{value(steady)}</span>
          <span className={styles.resultStateOk}>inside · settles</span>
        </div>
        <div className={styles.resultRow}>
          <span className={styles.resultName}>
            <span className={styles.badSquare} aria-hidden="true" />
            {baitLabel}
          </span>
          <span className={styles.resultValue}>{value(bait)}</span>
          <span className={styles.resultStateBad}>{pastBoundBps} bp past · undone</span>
        </div>
      </div>

      <figcaption className={styles.caption}>
        Local Anvil chain, DevStack demonstration run. Not a public network and not live protocol data.
      </figcaption>
    </figure>
  );
}
