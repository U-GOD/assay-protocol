import Link from "next/link";
import { ArchitectureDiagram } from "@/components/ArchitectureDiagram";
import { ButtonLink } from "@/components/ButtonLink";
import { CodeBlock } from "@/components/CodeBlock";
import { Digits } from "@/components/Digits";
import { formatUnitsTruncated } from "@/components/format";
import { HallmarkMark } from "@/components/HallmarkMark";
import { MeasurementScale } from "@/components/MeasurementScale";
import { devstackRun as run } from "./demo";
import styles from "./page.module.css";
import site from "./site.module.css";

const show = (v: bigint) => formatUnitsTruncated(v, run.decimals, 8);
const num = (v: bigint) => Number(show(v));

export default function Home() {
  return (
    <>
      <section className={styles.hero} aria-labelledby="hero-title">
        <div className={styles.copy}>
          <h1 id="hero-title" className={styles.title}>
            On-chain execution assurance for Uniswap v4.
          </h1>
          <p className={styles.lede}>
            A hook declares the most it may cost a trader. Before every guarded swap, Assay computes what the pool
            itself would deliver, then checks the real result against that declaration. A swap that breaks it does not
            settle, and the breach is recorded on-chain.
          </p>
          <div className={styles.actions}>
            <ButtonLink href="/how-it-works">How it works</ButtonLink>
            <ButtonLink href="/docs" variant="secondary">
              Read the documentation
            </ButtonLink>
          </div>
        </div>
        <figure className={styles.figure}>
          <figcaption className={styles.figHead}>
            <span className={styles.figTitle}>One guarded swap, two hooks</span>
            <span className={styles.figNote}>
              {run.trade}. Measured on a local Anvil chain with DevStack, not on a public network.
            </span>
          </figcaption>
          <div className={styles.declared}>
            <span className={styles.declaredLabel}>Both hooks declare</span>
            <HallmarkMark hallmark={run.hallmark} />
          </div>
          <MeasurementScale
            title="Where each hook's result landed against the declared envelope"
            axisLabel="DEMB the trader would receive"
            domain={[0.988, 0.9975]}
            ticks={[0.988, 0.99, 0.992, 0.994, 0.996]}
            baseline={num(run.baseline)}
            bound={num(run.bound)}
            boundLabel="Bound, 30 bp below"
            markers={[
              { label: run.steady.label, value: num(run.steady.amount), outcome: "ok" },
              { label: run.bait.label, value: num(run.bait.amount), outcome: "bad" },
            ]}
            tickDecimals={3}
            valueDecimals={8}
          />
          <dl className={styles.results}>
            <div>
              <dt>
                steady delivers <span className="mono num">{show(run.steady.amount)}</span>
              </dt>
              <dd>Inside the envelope. The swap settles.</dd>
            </div>
            <div>
              <dt>
                bait measures <span className="mono num">{show(run.bait.amount)}</span>
              </dt>
              <dd>
                {run.bait.pastBoundBps} bp past the bound. The swap is undone, nothing is delivered, and the violation
                is recorded.
              </dd>
            </div>
          </dl>
        </figure>
      </section>

      <div className={site.page}>
        <section className={site.section} aria-labelledby="problem">
          <div className={site.sectionHead}>
            <h2 id="problem">Declared is not the same as delivered</h2>
          </div>
          <div className={`${site.body} ${site.prose}`}>
            <p>
              Uniswap v4 hooks run custom code inside a pool&apos;s swap. A hook can charge a fee, return a rebate, or
              take part of the output. What a hook says it does and what it does to a particular trade can differ, and a
              trader usually learns which only after the swap has settled.
            </p>
            <p>
              Assay makes the declaration explicit and checks it during execution. The operator publishes a{" "}
              <strong>hallmark</strong>: the highest LP fee and the largest extra cost, in basis points per swap
              direction, the hook may impose. Every swap sent through <code>AssayRouter</code> is measured against it
              before it is allowed to settle.
            </p>
          </div>
        </section>

        <section className={site.section} aria-labelledby="flow">
          <div className={site.sectionHead}>
            <h2 id="flow">How a guarded swap works</h2>
            <p>Seven steps, from registration to settlement.</p>
          </div>
          <div className={site.body}>
            <ol className={site.steps}>
              <li>
                <div>
                  <h3>Register</h3>
                  <p>
                    The operator registers the hook under a name in the Assay ENS namespace. Only the hook, its owner,
                    or an account the hook approves can register it.
                  </p>
                </div>
              </li>
              <li>
                <div>
                  <h3>Declare</h3>
                  <p>The operator publishes a hallmark. Tightening it applies at once; loosening it waits two days.</p>
                </div>
              </li>
              <li>
                <div>
                  <h3>Bond and activate</h3>
                  <p>The operator bonds native ETH (at least 0.05 ETH on test networks) and activates the hook.</p>
                </div>
              </li>
              <li>
                <div>
                  <h3>Request</h3>
                  <p>
                    A trader or agent sends a single-hop swap to <code className="mono">AssayRouter</code>, with its own
                    limit.
                  </p>
                </div>
              </li>
              <li>
                <div>
                  <h3>Compute the baseline</h3>
                  <p>
                    CurveMeter computes, from the pool&apos;s state at that moment, exactly what the pool&apos;s own
                    curve would deliver at the hallmark&apos;s maximum fee.
                  </p>
                </div>
              </li>
              <li>
                <div>
                  <h3>Execute in a measured frame</h3>
                  <p>The router runs the real swap through the PoolManager and the hook, and observes the result.</p>
                </div>
              </li>
              <li>
                <div>
                  <h3>Compare and settle</h3>
                  <p>
                    Within the bound, the swap settles. After a clean, complete measurement past the bound, the swap is
                    undone and a violation is recorded. In every other case the swap is refused and nothing is recorded.
                  </p>
                </div>
              </li>
            </ol>
          </div>
        </section>

        <section className={site.section} aria-labelledby="architecture">
          <div className={site.sectionHead}>
            <h2 id="architecture">Architecture</h2>
            <p>
              Four Assay contracts around an unmodified Uniswap v4 PoolManager. There is no admin after deployment.{" "}
              <Link href="/protocol">Component details</Link>
            </p>
          </div>
          <div className={site.body}>
            <ArchitectureDiagram />
          </div>
        </section>

        <section className={site.section} aria-labelledby="boundaries">
          <div className={site.sectionHead}>
            <h2 id="boundaries">What the guarantee covers</h2>
            <p>
              The limits matter as much as the checks. <Link href="/security">Security and scope</Link>
            </p>
          </div>
          <div className={`${site.body} ${site.pair}`}>
            <div className={site.prose}>
              <h3>Assay checks</h3>
              <ul>
                <li>
                  Single-hop swaps through <code>AssayRouter</code>, between two standard ERC-20 tokens.
                </li>
                <li>Exact input and exact output, against a bound derived from the baseline and the hallmark.</li>
                <li>That the hook is active, bonded, and still runs the code that was registered.</li>
              </ul>
            </div>
            <div className={site.prose}>
              <h3>Assay does not</h3>
              <ul>
                <li>Make a hook safe, or say anything about swaps through other routers.</li>
                <li>
                  Support custom-curve hooks, multi-hop routes, native ETH pairs, or fee-on-transfer and rebasing
                  tokens.
                </li>
                <li>Insure anyone. The bond is a deterrent and the source of a reporter&apos;s bounty.</li>
                <li>Treat a failed swap as a violation. Reverts, partial fills and meter limits record nothing.</li>
              </ul>
            </div>
          </div>
        </section>

        <section className={site.section} aria-labelledby="demonstration">
          <div className={site.sectionHead}>
            <h2 id="demonstration">Reproduce the demonstration</h2>
            <p>
              The figure above comes from this run. Anyone with Foundry can repeat it on a local chain, following{" "}
              <code className="mono">docs/frontend/DEVSTACK.md</code> in the repository.
            </p>
          </div>
          <div className={site.body}>
            <table className={`${site.table} ${site.stack}`}>
              <caption>
                {run.source}. {run.trade}. Amounts in DEMB base units (18 decimals).
              </caption>
              <thead>
                <tr>
                  <th scope="col">Quantity</th>
                  <th scope="col">Base units</th>
                  <th scope="col">Result</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <td>Baseline</td>
                  <td className={site.numeric} data-label="Base units"><Digits value={run.baseline} /></td>
                  <td data-label="Result">What the pool would deliver at the 0.3% maximum fee</td>
                </tr>
                <tr>
                  <td>Bound</td>
                  <td className={site.numeric} data-label="Base units"><Digits value={run.bound} /></td>
                  <td data-label="Result">30 bp below the baseline, rounded down</td>
                </tr>
                <tr>
                  <td>steady (takes 10 bp)</td>
                  <td className={site.numeric} data-label="Base units"><Digits value={run.steady.amount} /></td>
                  <td data-label="Result">Executed</td>
                </tr>
                <tr>
                  <td>bait (takes 75 bp)</td>
                  <td className={site.numeric} data-label="Base units"><Digits value={run.bait.amount} /></td>
                  <td data-label="Result">Violation recorded; hook suspended, bond frozen</td>
                </tr>
              </tbody>
            </table>
            <CodeBlock>
              <code>{`anvil
forge script script/DevStack.s.sol --rpc-url http://127.0.0.1:8545 --broadcast --unlocked \\
  --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
forge script script/DevStack.s.sol --sig "demo()" --rpc-url http://127.0.0.1:8545 --broadcast --unlocked \\
  --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266`}</code>
            </CodeBlock>
            <p className={site.note}>
              Run from <code className="mono">contracts/</code>. Both hooks are test fixtures from the repository. The
              sender is Anvil&apos;s default account 0, which exists only on a local development chain.
            </p>
          </div>
        </section>

        <section className={site.section} aria-labelledby="evidence">
          <div className={site.sectionHead}>
            <h2 id="evidence">Evidence and status</h2>
          </div>
          <div className={`${site.body} ${site.prose}`}>
            <ul>
              <li>
                <strong>Baseline accuracy.</strong> CurveMeter was compared with the PoolManager on 217,988 swaps, with
                0 mismatches.
              </li>
              <li>
                <strong>Invariants.</strong> 18 protocol invariants, each named in the plan together with the tests
                that cover it.
              </li>
              <li>
                <strong>Reviews.</strong> Six internal review documents are published in the repository. No external
                audit has been performed.
              </li>
              <li>
                <strong>Deployment.</strong> Nothing is deployed on a public network yet. The application shows no
                protocol data until a network is configured.
              </li>
            </ul>
          </div>
        </section>

        <section className={site.section} aria-labelledby="start">
          <div className={site.sectionHead}>
            <h2 id="start">Start here</h2>
          </div>
          <div className={`${site.body} ${site.prose}`}>
            <p>Read how the measurement works, check the limits, then run the stack yourself.</p>
            <div className={site.cta}>
              <ButtonLink href="/docs">Read the documentation</ButtonLink>
              <ButtonLink href="/security" variant="secondary">
                Security and scope
              </ButtonLink>
            </div>
          </div>
        </section>
      </div>
    </>
  );
}
