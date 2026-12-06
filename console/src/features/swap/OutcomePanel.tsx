"use client";

import { formatBlock, shortAddress } from "@/components/format";
import { MeasurementScale } from "@/components/MeasurementScale";
import type { Measurement, PoolInfo, SwapOutcome } from "@/protocol/boundary";
import { AddressText, Readout } from "../ui";
import styles from "./swap.module.css";
import { formatToken, inputToken, type Mode, outputToken, scaleFor, unspecifiedToken } from "./present";
import { outcomeWording } from "./wording";

interface Props {
  outcome: SwapOutcome;
  /** True for a simulation result, false for an outcome decoded from a receipt. */
  predicted: boolean;
  baselineAvailable: boolean;
  pool: PoolInfo;
  zeroForOne: boolean;
  mode: Mode;
  tx?: { hash: string; block: bigint };
  /** Fixture mode: values are prepared fixture results, labeled as such. */
  fixture?: boolean;
  headingLevel?: 2 | 3;
}

function measurementOf(o: SwapOutcome): Measurement | undefined {
  return o.kind === "failed" ? undefined : o.measurement;
}

export function OutcomePanel({ outcome, predicted, baselineAvailable, pool, zeroForOne, mode, tx, fixture = false, headingLevel = 3 }: Props) {
  const w = outcomeWording(outcome, predicted);
  const m = measurementOf(outcome);
  const unit = unspecifiedToken(pool, zeroForOne, mode);
  const H = headingLevel === 2 ? "h2" : "h3";
  const measuredWord = predicted ? "Predicted" : outcome.kind === "executed" ? "Delivered" : "Measured";
  const sideWord = mode === "exact-input" ? "amount out" : "amount in";
  const showMeasurement = m !== undefined && baselineAvailable;

  return (
    <div className={`${styles.outcome} ${styles[w.tone]}`}>
      <div className={styles.outcomeHead}>
        <span className={styles.outcomeKicker}>{predicted ? "Simulation" : "Execution result"}</span>
      </div>
      <H className={styles.outcomeTitle}>{w.title}</H>
      <p className={styles.outcomeText}>{w.text}</p>
      {fixture ? <p className={styles.fixtureNote}>Fixture result, prepared in advance. Not measured on a chain.</p> : null}

      {outcome.kind === "executed" ? (
        <dl className={styles.facts}>
          <dt>{predicted ? "Would pay" : "Paid"}</dt>
          <dd>{formatToken(outcome.amountIn, inputToken(pool, zeroForOne))}</dd>
          <dt>{predicted ? "Would receive" : "Received"}</dt>
          <dd>{formatToken(outcome.amountOut, outputToken(pool, zeroForOne))}</dd>
          {outcome.inputRefund > 0n ? (
            <>
              <dt>Input refunded</dt>
              <dd>{formatToken(outcome.inputRefund, inputToken(pool, zeroForOne))}</dd>
            </>
          ) : null}
        </dl>
      ) : null}

      {showMeasurement ? (
        <>
          <div className={styles.readoutWrap}>
            <Readout
              caption={fixture ? (predicted ? "Predicted measurement, prepared fixture values" : "Measurement, prepared fixture values") : predicted ? "Predicted measurement" : "Measurement from the receipt"}
              rows={[
                { quantity: "Baseline", source: "CurveMeter: the pool's own curve at the hallmark's maximum fee", value: formatToken(m.baseline, unit) },
                {
                  quantity: "Bound",
                  source: `D-003: ${m.maxExtraBps} bp ${mode === "exact-input" ? "below" : "above"} the baseline, hallmark v${m.hallmarkVersion}`,
                  value: formatToken(m.bound, unit),
                },
                { quantity: `${measuredWord} ${sideWord}`, source: fixture ? "Fixture result" : predicted ? "Simulation" : "Transaction receipt", value: formatToken(m.actual, unit) },
                {
                  quantity: "Margin to the bound",
                  source: "Reported with the outcome",
                  value: m.marginBps < 0 ? `${-m.marginBps} bp past the bound` : `${m.marginBps} bp inside`,
                },
              ]}
            />
          </div>
          <Scale m={m} unit={unit.decimals} symbol={unit.symbol} label={measuredWord} exactInput={mode === "exact-input"} ok={m.marginBps >= 0} />
        </>
      ) : m !== undefined ? (
        <p className={styles.note}>
          This simulation could not compute the baseline (the network allows only a plain call), so no bound or margin is
          shown. The outcome above is still a prediction.
        </p>
      ) : null}

      {outcome.kind === "violation-recorded" ? (
        <dl className={styles.facts}>
          <dt>Bounty recipient</dt>
          <dd>
            <AddressText value={outcome.reporter} copy />
          </dd>
          <dt>Strikes after this violation</dt>
          <dd>{outcome.strikes} of 3</dd>
          <dt>Evidence hash</dt>
          <dd>
            <code title={outcome.evidenceHash}>{shortAddress(outcome.evidenceHash)}</code>
          </dd>
        </dl>
      ) : null}

      {tx ? (
        <dl className={styles.facts}>
          <dt>Transaction</dt>
          <dd>
            <AddressText value={tx.hash} copy />
          </dd>
          <dt>Included in block</dt>
          <dd className="mono num">{formatBlock(tx.block)}</dd>
        </dl>
      ) : null}
    </div>
  );
}

function Scale({ m, unit, symbol, label, exactInput, ok }: { m: Measurement; unit: number; symbol: string; label: string; exactInput: boolean; ok: boolean }) {
  const n = (v: bigint) => Number(v) / 10 ** unit; // display position only
  const values = [n(m.baseline), n(m.bound), n(m.actual)];
  const { domain, ticks, decimals } = scaleFor(values);
  return (
    <div className={styles.scale}>
      <MeasurementScale
        title={`${label} amount against the declared envelope`}
        axisLabel={`${symbol} ${exactInput ? "the trader receives" : "the trader pays"}`}
        domain={domain}
        ticks={ticks}
        baseline={n(m.baseline)}
        bound={n(m.bound)}
        boundLabel={`Bound, ${m.maxExtraBps} bp`}
        markers={[{ label, value: n(m.actual), outcome: ok ? "ok" : "bad" }]}
        tickDecimals={decimals}
        valueDecimals={Math.min(unit, 8)}
      />
    </div>
  );
}
