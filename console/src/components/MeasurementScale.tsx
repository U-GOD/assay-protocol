import { useId } from "react";
import { labelAnchor, scaleX } from "./scale";
import styles from "./MeasurementScale.module.css";

export interface ScaleMarker {
  label: string;
  value: number;
  outcome: "ok" | "bad";
}

export interface MeasurementScaleProps {
  /** Accessible title of the figure. */
  title: string;
  /** Axis caption, for example "WETH delivered to the trader". */
  axisLabel: string;
  domain: readonly [number, number];
  ticks: readonly number[];
  baseline: number;
  bound: number;
  boundLabel: string;
  markers: readonly ScaleMarker[];
  /** Decimal places for tick labels. */
  tickDecimals: number;
  /** Decimal places for values in the text description. */
  valueDecimals: number;
}

const W = 680;
const RANGE: readonly [number, number] = [36, W - 36];
const AXIS_Y = 150;
const TOP = 44;

/**
 * The signature graphic (DESIGN_SYSTEM.md section 1): baseline, bound, the declared envelope between them,
 * and where each delivered amount landed. The bound sits below the baseline for exact input (the trader
 * must receive at least the bound). Rendered as SVG with a complete text description.
 */
export function MeasurementScale(props: MeasurementScaleProps) {
  const { title, axisLabel, domain, ticks, baseline, bound, boundLabel, markers, tickDecimals, valueDecimals } = props;
  const id = useId();
  const x = (v: number) => scaleX(v, domain, RANGE);
  const xb = x(baseline);
  const xbound = x(bound);
  const fmt = (v: number) => v.toFixed(valueDecimals);
  const description =
    `Baseline ${fmt(baseline)}. ${boundLabel}: ${fmt(bound)}. ` +
    markers
      .map((m) => `${m.label} delivered ${fmt(m.value)}, ${m.outcome === "ok" ? "inside the envelope" : "past the bound"}.`)
      .join(" ");

  return (
    <div className={styles.wrap}>
      <svg className={styles.svg} viewBox={`0 0 ${W} 200`} role="img" aria-labelledby={`${id}-t ${id}-d`}>
      <title id={`${id}-t`}>{title}</title>
      <desc id={`${id}-d`}>{description}</desc>
      <rect x={Math.min(xbound, xb)} y={TOP + 14} width={Math.abs(xb - xbound)} height={AXIS_Y - TOP - 14} className={styles.envelope} />
      <line x1={RANGE[0]} x2={RANGE[1]} y1={AXIS_Y} y2={AXIS_Y} className={styles.axis} />
      {ticks.map((t) => (
        <g key={t}>
          <line x1={x(t)} x2={x(t)} y1={AXIS_Y} y2={AXIS_Y + 6} className={styles.tick} />
          <text x={x(t)} y={AXIS_Y + 22} textAnchor="middle" className={styles.tickLabel}>
            {t.toFixed(tickDecimals)}
          </text>
        </g>
      ))}
      <line x1={xb} x2={xb} y1={TOP} y2={AXIS_Y} className={styles.baseline} />
      <text x={xb} y={TOP - 10} textAnchor="middle" className={styles.baselineLabel}>
        Baseline
      </text>
      <line x1={xbound} x2={xbound} y1={TOP} y2={AXIS_Y} className={styles.bound} />
      <text x={xbound} y={TOP - 10} textAnchor="middle" className={styles.boundLabel}>
        {boundLabel}
      </text>
      {markers.map((m, i) => {
        const mx = x(m.value);
        const my = TOP + 34 + i * 26;
        const anchor = labelAnchor(mx, RANGE);
        return (
          <g key={m.label} className={m.outcome === "ok" ? styles.ok : styles.bad}>
            <line x1={mx} x2={mx} y1={my + 6} y2={AXIS_Y} className={styles.stem} />
            {m.outcome === "ok" ? <circle cx={mx} cy={my} r={6} /> : <rect x={mx - 6} y={my - 6} width={12} height={12} />}
            <text x={anchor === "end" ? mx - 12 : mx + 12} y={my + 4} textAnchor={anchor} className={styles.markerLabel}>
              {m.label}
            </text>
          </g>
        );
      })}
      <text x={W / 2} y={196} textAnchor="middle" className={styles.axisLabel}>
        {axisLabel}
      </text>
    </svg>
      <p className={styles.legend}>
        <span className={styles.swatch} aria-hidden="true" />
        Declared envelope: from the bound to the baseline
      </p>
    </div>
  );
}
