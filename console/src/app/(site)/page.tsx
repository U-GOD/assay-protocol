import { ButtonLink } from "@/components/ButtonLink";
import { HallmarkMark } from "@/components/HallmarkMark";
import { MeasurementScale } from "@/components/MeasurementScale";
import { heroExample as ex } from "./example";
import styles from "./page.module.css";

export default function Home() {
  return (
    <section className={styles.hero} aria-labelledby="hero-title">
      <div className={styles.copy}>
        <h1 id="hero-title" className={styles.title}>
          On-chain execution assurance for Uniswap v4.
        </h1>
        <p className={styles.lede}>
          A hook declares the most it may cost a trader. Before every guarded swap, Assay computes what the
          pool itself would pay, then checks the real result against that declaration. A swap that breaks it does
          not settle, and the breach is recorded on-chain.
        </p>
        <div className={styles.actions}>
          <ButtonLink href="/app">Open the app</ButtonLink>
          <ButtonLink href="/docs" variant="secondary">
            Read the documentation
          </ButtonLink>
        </div>
      </div>
      <figure className={styles.figure}>
        <figcaption className={styles.figHead}>
          <span className={styles.figTitle}>One guarded swap, two hooks</span>
          <span className={styles.figNote}>{ex.trade}. Example values.</span>
        </figcaption>
        <div className={styles.declared}>
          <span className={styles.declaredLabel}>Both hooks declare</span>
          <HallmarkMark hallmark={ex.hallmark} />
        </div>
        <MeasurementScale
          title="Where each hook's result landed against the declared envelope"
          axisLabel="WETH delivered to the trader"
          domain={[0.806, 0.8145]}
          ticks={[0.806, 0.808, 0.81, 0.812, 0.814]}
          baseline={ex.baseline}
          bound={ex.bound}
          boundLabel="Bound, 30 bp below"
          markers={[
            { label: "Hook A", value: ex.hookA, outcome: "ok" },
            { label: "Hook B", value: ex.hookB, outcome: "bad" },
          ]}
          tickDecimals={3}
          valueDecimals={8}
        />
        <dl className={styles.results}>
          <div>
            <dt>Hook A delivers <span className="mono num">{ex.hookA.toFixed(8)}</span></dt>
            <dd>Inside the envelope. The swap settles.</dd>
          </div>
          <div>
            <dt>Hook B delivers <span className="mono num">{ex.hookB.toFixed(8)}</span></dt>
            <dd>{ex.hookBPastBoundBps} bp past the bound. The swap is undone and the violation is recorded.</dd>
          </div>
        </dl>
      </figure>
    </section>
  );
}
