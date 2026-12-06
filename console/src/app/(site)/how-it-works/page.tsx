import type { Metadata } from "next";
import Link from "next/link";
import { formatUnitsTruncated } from "@/components/format";
import { HallmarkMark } from "@/components/HallmarkMark";
import { Status } from "@/components/Status";
import { devstackRun as run } from "../demo";
import site from "../site.module.css";

export const metadata: Metadata = { title: "How it works" };

const show = (v: bigint) => formatUnitsTruncated(v, run.decimals, 8);

export default function HowItWorksPage() {
  return (
    <div className={site.page}>
      <header className={site.header}>
        <p className={site.eyebrow}>How it works</p>
        <h1 className={site.h1}>A declaration, a measurement, and a consequence</h1>
        <p className={site.lede}>
          A hook operator states the most the hook may cost a trader. Assay measures every guarded swap against that
          statement before the swap is allowed to settle, and records a breach on-chain.
        </p>
      </header>

      <section className={site.section} aria-labelledby="registration">
        <div className={site.sectionHead}>
          <h2 id="registration">Registration</h2>
        </div>
        <div className={`${site.body} ${site.prose}`}>
          <p>
            The operator registers the hook under a label, which becomes an ENS name such as{" "}
            <code>steady.assay.eth</code>. Only the hook, its owner, or an account the hook approves can register it,
            and the registering account becomes the operator permanently. The registry pins the hook&apos;s code hash;
            if the code at that address ever changes, the hook can no longer be used through Assay.
          </p>
          <p>
            Labels are first come, first served. A label is not proof of who operates a hook: identity is the full name
            together with the registered hook address.
          </p>
          <p>
            Hooks that can replace the pool&apos;s pricing (custom curves, permission <code>beforeSwapReturnDelta</code>)
            or return liquidity deltas cannot be registered at all.
          </p>
        </div>
      </section>

      <section className={site.section} aria-labelledby="hallmark">
        <div className={site.sectionHead}>
          <h2 id="hallmark">The hallmark</h2>
        </div>
        <div className={`${site.body} ${site.prose}`}>
          <p>A hallmark has three limits and a version number:</p>
          <ul>
            <li>the highest LP fee the pool may charge, in pips (3000 pips is 0.3%);</li>
            <li>the largest extra cost, in basis points, for swaps from token 0 to token 1;</li>
            <li>the same for swaps from token 1 to token 0.</li>
          </ul>
          <p>
            <HallmarkMark hallmark={run.hallmark} />
          </p>
          <p>
            The operator can tighten a hallmark at any time, with immediate effect. Loosening it waits two days, so
            traders and agents can see a change coming. A hallmark is a declaration, not proof; evidence comes only
            from guarded execution.
          </p>
        </div>
      </section>

      <section className={site.section} aria-labelledby="bond">
        <div className={site.sectionHead}>
          <h2 id="bond">The bond</h2>
        </div>
        <div className={`${site.body} ${site.prose}`}>
          <p>
            Before a hook can be activated, its operator deposits a bond in native ETH: at least 0.05 ETH on test
            networks. Unbonding takes three days, longer than the hallmark timelock, so an operator cannot loosen the
            hallmark and leave before it applies.
          </p>
          <p>
            The bond is a deterrent and the source of a reporter&apos;s bounty. It is not insurance and compensates
            nobody. Guarded traders do not need compensation for a measured violation, because that swap is undone.
          </p>
        </div>
      </section>

      <section className={site.section} aria-labelledby="baseline">
        <div className={site.sectionHead}>
          <h2 id="baseline">Baseline and bound</h2>
        </div>
        <div className={`${site.body} ${site.prose}`}>
          <p>
            For each guarded swap, CurveMeter reads the pool&apos;s state and computes the <strong>baseline</strong>: what
            the pool&apos;s own concentrated-liquidity curve would deliver, with no hook involved, at the hallmark&apos;s
            maximum LP fee. It matches the PoolManager&apos;s own computation exactly.
          </p>
          <p>The bound allows the hallmark&apos;s extra cost for the swap&apos;s direction. Rounding always goes the hook&apos;s way, so a rounding difference can never count as a violation:</p>
          <ul>
            <li>
              Exact input: the trader must receive at least <code>floor(baseline * (10000 - maxExtraBps) / 10000)</code>.
            </li>
            <li>
              Exact output: the trader must pay at most <code>ceil(baseline * (10000 + maxExtraBps) / 10000)</code>.
            </li>
          </ul>
          <p>
            Worked example, from the local DevStack run ({run.trade}): the baseline is {show(run.baseline)} DEMB. With 30 bp
            allowed, the bound is {show(run.bound)} DEMB. A hook taking 10 bp delivers {show(run.steady.amount)}, inside
            the bound. A hook taking 75 bp would deliver {show(run.bait.amount)}, past it.
          </p>
        </div>
      </section>

      <section className={site.section} aria-labelledby="outcomes">
        <div className={site.sectionHead}>
          <h2 id="outcomes">Three outcomes</h2>
          <p>Only one of them is a violation.</p>
        </div>
        <div className={site.body}>
          <div className={site.tableScroll} role="group" aria-label="Table, scrolls horizontally on narrow screens" tabIndex={0}>
<table className={site.table}>
            <thead>
              <tr>
                <th scope="col">Outcome</th>
                <th scope="col">When</th>
                <th scope="col">What happens</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td><Status tone="ok">Executed</Status></td>
                <td>The result is within the bound and the trader&apos;s own limit.</td>
                <td>The swap settles.</td>
              </tr>
              <tr>
                <td><Status tone="bad">Violation recorded</Status></td>
                <td>A clean, complete measurement lands past the bound.</td>
                <td>The swap is undone and no tokens move. The violation is recorded with its evidence, the hook is suspended and the whole bond is frozen.</td>
              </tr>
              <tr>
                <td><Status tone="warn">Refused</Status></td>
                <td>Anything else: the hook reverts or runs out of gas, a fill is partial, the swap exceeds the meter&apos;s limits, the pool&apos;s fee is above the hallmark, or the hook is not active and bonded.</td>
                <td>The swap does not happen. Nothing is recorded against the hook.</td>
              </tr>
            </tbody>
          </table>
</div>
        </div>
      </section>

      <section className={site.section} aria-labelledby="after">
        <div className={site.sectionHead}>
          <h2 id="after">After a violation</h2>
        </div>
        <div className={`${site.body} ${site.prose}`}>
          <ul>
            <li>The hook is suspended and its strike count rises. It cannot be used through Assay.</li>
            <li>
              After one day, anyone can settle the frozen bond: 20% goes to the reporter named in the swap (the account that sent the swap, unless it named another address), and 80% is burned, locked in the vault for good.
            </li>
            <li>
              After two days, the operator may reinstate the hook. It returns to Registered and needs a new bond before it
              can be activated again.
            </li>
            <li>The third strike revokes the hook permanently. Its label can never name another hook.</li>
          </ul>
        </div>
      </section>

      <section className={site.section} aria-labelledby="read-more">
        <div className={site.sectionHead}>
          <h2 id="read-more">In the documentation</h2>
        </div>
        <div className={`${site.body} ${site.prose}`}>
          <ul>
            <li>
              <Link href="/docs/concepts/measurement">Measurement, step by step</Link>
            </li>
            <li>
              <Link href="/docs/concepts/envelope">The cost envelope</Link>
            </li>
            <li>
              <Link href="/docs/architecture/failures">Every failure mode and what it records</Link>
            </li>
            <li>
              <Link href="/docs/operators/prepare">Prepare a hook for registration</Link>
            </li>
          </ul>
        </div>
      </section>
    </div>
  );
}
