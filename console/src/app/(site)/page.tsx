import Link from "next/link";
import { ArchitectureDiagram } from "@/components/ArchitectureDiagram";
import { ButtonLink } from "@/components/ButtonLink";
import { CodeBlock } from "@/components/CodeBlock";
import { Digits } from "@/components/Digits";
import { ExecutionBoundary } from "@/components/ExecutionBoundary";
import { formatUnitsTruncated } from "@/components/format";
import { HallmarkMark } from "@/components/HallmarkMark";
import { Status } from "@/components/Status";
import { devstackRun as run } from "./demo";
import styles from "./page.module.css";
import site from "./site.module.css";

const show = (v: bigint) => formatUnitsTruncated(v, run.decimals, 8);
const num = (v: bigint) => Number(show(v));

const facts = [
  {
    index: "01",
    title: "Hook-free baseline",
    text: "CurveMeter reads PoolManager state and computes what the pool's own curve would deliver at the hallmark's maximum fee.",
  },
  {
    index: "02",
    title: "Declared envelope",
    text: "An operator publishes a maximum LP fee and an extra cost in basis points for each direction. Loosening it waits two days.",
  },
  {
    index: "03",
    title: "Measured, or undone",
    text: "A clean result past the bound reverts the inner swap and records the violation. A failed swap records nothing.",
  },
  {
    index: "04",
    title: "Identity with consequence",
    text: "ENS names resolve status, hallmark and bond from contract state. The name points at the hook; the hook points at the consequence.",
  },
] as const;

const steps = [
  {
    phase: "Declare",
    note: "The operator makes a public claim.",
    items: [
      ["Register", "The operator registers the hook under a name in the Assay ENS namespace. Only the hook, its owner, or an account the hook approves can register it."],
      ["Declare", "The operator publishes a hallmark. Tightening it applies at once; loosening it waits two days."],
      ["Bond and activate", "The operator bonds native ETH (at least 0.05 ETH on test networks) and activates the hook."],
    ],
  },
  {
    phase: "Measure",
    note: "The router checks the claim in the same transaction.",
    items: [
      ["Request", "A trader or agent sends a single-hop swap to AssayRouter, with its own limit."],
      ["Compute the baseline", "CurveMeter computes, from pool state at that moment, exactly what the pool's own curve would deliver at the hallmark's maximum fee."],
      ["Execute in a measured frame", "The router runs the real swap through the PoolManager and the hook, and observes the result."],
    ],
  },
  {
    phase: "Enforce",
    note: "The result settles, or it does not.",
    items: [
      ["Compare and settle", "Within the bound, the swap settles. After a clean, complete measurement past the bound, the swap is undone and a violation is recorded. In every other case the swap is refused and nothing is recorded."],
    ],
  },
] as const;

const boundaries = [
  {
    title: "Assay checks",
    tone: "checked" as const,
    items: [
      "Single-hop swaps through AssayRouter, between two standard ERC-20 tokens.",
      "Exact input and exact output, against a bound derived from the baseline and the hallmark.",
      "That the hook is active, bonded, and still runs the code that was registered.",
    ],
  },
  {
    title: "Assay does not",
    tone: "outside" as const,
    items: [
      "Make a hook safe, or say anything about swaps through other routers.",
      "Support custom-curve hooks, multi-hop routes, native ETH pairs, or fee-on-transfer and rebasing tokens.",
      "Insure anyone. The bond is a deterrent and the source of a reporter's bounty.",
      "Treat a failed swap as a violation. Reverts, partial fills and meter limits record nothing.",
    ],
  },
] as const;

export default function Home() {
  return (
    <>
      <section className={styles.hero} aria-labelledby="hero-title">
        <div className={styles.heroInner}>
          <div className={styles.copy}>
            <p className={styles.heroLabel}>Uniswap v4 / execution assurance</p>
            <h1 id="hero-title" className={styles.title}>
              Execution
              <br />
              assurance for
              <br />
              Uniswap v4.
            </h1>
            <p className={styles.lede}>
              A hook declares the most it may cost a trader. Before every guarded swap, Assay computes what the pool
              itself would deliver, then checks the real result against that declaration. A swap that breaks it does
              not settle, and the breach is recorded on-chain.
            </p>
            <div className={styles.actions}>
              <ButtonLink href="/app">Open the app</ButtonLink>
              <ButtonLink href="/how-it-works" variant="secondary">
                See how measurement works
              </ButtonLink>
            </div>
            <p className={styles.heroNote}>
              Open source. Deployed on Sepolia, a public test network, under <code>assay.eth</code>. The execution
              record shown here was measured on a local Anvil chain with the repository&apos;s own contracts.
            </p>
          </div>
          <div className={styles.instrument}>
            <ExecutionBoundary
              baseline={num(run.baseline)}
              bound={num(run.bound)}
              steady={num(run.steady.amount)}
              bait={num(run.bait.amount)}
              steadyLabel={run.steady.label}
              baitLabel={run.bait.label}
              boundBps={run.hallmark.maxExtraBps0to1}
              pastBoundBps={run.bait.pastBoundBps}
              hallmark={run.hallmark}
              domain={[0.988, 0.9975]}
              ticks={[0.988, 0.99, 0.992, 0.994, 0.996]}
              trade={run.trade}
              decimals={8}
            />
          </div>
        </div>

        <div className={styles.factRail}>
          {facts.map((fact) => (
            <div key={fact.index} className={styles.fact}>
              <span className={styles.factIndex}>{fact.index}</span>
              <div>
                <h2 className={styles.factTitle}>{fact.title}</h2>
                <p>{fact.text}</p>
              </div>
            </div>
          ))}
        </div>
      </section>

      <div className={site.page}>
        <section className={`${site.section} ${styles.claim}`} aria-labelledby="problem">
          <div className={site.sectionHead}>
            <span className={styles.sectionLabel}>01 / the distinction</span>
            <h2 id="problem">Declared is not the same as delivered</h2>
          </div>
          <div className={styles.claimBody}>
            <div className={styles.claimText}>
              <p>
                Uniswap v4 hooks run custom code inside a pool&apos;s swap. A hook can charge a fee, return a rebate, or
                take part of the output. What a hook says it does and what it does to a particular trade can differ, and
                a trader usually learns which only after the swap has settled.
              </p>
              <p>
                Assay makes the declaration explicit and checks it during execution. The operator publishes a{" "}
                <strong>hallmark</strong>: the highest LP fee and the largest extra cost, in basis points per swap
                direction, the hook may impose. Every swap sent through <code>AssayRouter</code> is measured against it
                before it is allowed to settle.
              </p>
              <Link href="/docs/concepts/hallmarks" className={styles.textLink}>
                Read the concept
              </Link>
            </div>
            <div className={styles.compare}>
              <div className={styles.compareCard}>
                <div className={styles.compareHead}>
                  <span className={styles.compareLabel}>Declaration</span>
                  <span className={styles.compareMeta}>a claim</span>
                </div>
                <HallmarkMark hallmark={run.hallmark} />
                <p className={styles.compareText}>
                  The operator says the hook will stay inside these limits. Nothing about the declaration proves what
                  the code will do.
                </p>
              </div>
              <div className={`${styles.compareCard} ${styles.compareMeasured}`}>
                <div className={styles.compareHead}>
                  <span className={styles.compareLabel}>Measurement</span>
                  <span className={styles.compareMeta}>evidence</span>
                </div>
                <dl className={styles.miniReadout}>
                  <div>
                    <dt>Baseline</dt>
                    <dd>{show(run.baseline)}</dd>
                  </div>
                  <div>
                    <dt>Bound</dt>
                    <dd>{show(run.bound)}</dd>
                  </div>
                  <div>
                    <dt>steady delivered</dt>
                    <dd className={styles.goodValue}>{show(run.steady.amount)}</dd>
                  </div>
                  <div>
                    <dt>bait measured</dt>
                    <dd className={styles.badValue}>{show(run.bait.amount)}</dd>
                  </div>
                </dl>
                <p className={styles.compareText}>
                  Values from the local DevStack run, labeled wherever they appear. The bound is {run.hallmark.maxExtraBps0to1} bp below
                  the baseline.
                </p>
              </div>
            </div>
          </div>
        </section>

        <section className={site.section} aria-labelledby="flow">
          <div className={site.sectionHead}>
            <span className={styles.sectionLabel}>02 / the mechanism</span>
            <h2 id="flow">How a guarded swap works</h2>
            <p>Seven steps, from registration to settlement.</p>
          </div>
          <div className={`${site.body} ${styles.flow}`}>
            {steps.map((group) => (
              <div key={group.phase} className={styles.phase}>
                <div className={styles.phaseHead}>
                  <h3>{group.phase}</h3>
                  <p>{group.note}</p>
                </div>
                <ol className={styles.stepList}>
                  {group.items.map(([title, text], i) => (
                    <li key={title}>
                      <span className={styles.stepIndex}>{String(steps.slice(0, steps.indexOf(group)).reduce((n, g) => n + g.items.length, 0) + i + 1).padStart(2, "0")}</span>
                      <div>
                        <h4>{title}</h4>
                        <p>{text}</p>
                      </div>
                    </li>
                  ))}
                </ol>
              </div>
            ))}
          </div>
        </section>

        <section className={site.section} aria-labelledby="architecture">
          <div className={site.sectionHead}>
            <span className={styles.sectionLabel}>03 / the system</span>
            <h2 id="architecture">Four contracts around an unmodified PoolManager</h2>
            <p>
              Assay adds no code to Uniswap v4 itself. <Link href="/protocol">Component details</Link>
            </p>
          </div>
          <div className={site.body}>
            <div className={styles.board}>
              <div className={styles.boardHead}>
                <span>System boundary</span>
                <span>Assay contracts in blue</span>
              </div>
              <ArchitectureDiagram />
            </div>
          </div>
        </section>

        <section className={site.section} aria-labelledby="boundaries">
          <div className={site.sectionHead}>
            <span className={styles.sectionLabel}>04 / the boundary</span>
            <h2 id="boundaries">What the guarantee covers</h2>
            <p>
              The limits matter as much as the checks. <Link href="/security">Security and scope</Link>
            </p>
          </div>
          <div className={`${site.body} ${styles.ledger}`}>
            {boundaries.map((column) => (
              <div key={column.title} className={`${styles.ledgerColumn} ${styles[column.tone]}`}>
                <div className={styles.ledgerHead}>
                  <h3>{column.title}</h3>
                  <span>{column.tone === "checked" ? "inside the line" : "outside the line"}</span>
                </div>
                <ul>
                  {column.items.map((item) => (
                    <li key={item}>{item}</li>
                  ))}
                </ul>
              </div>
            ))}
          </div>
        </section>

        <section className={site.section} aria-labelledby="demonstration">
          <div className={site.sectionHead}>
            <span className={styles.sectionLabel}>05 / the proof</span>
            <h2 id="demonstration">Reproduce the demonstration</h2>
            <p>
              The figure above comes from this run. Anyone with Foundry can repeat it on a local chain, following the{" "}
              <Link href="/docs/developers/devstack">local stack guide</Link>.
            </p>
          </div>
          <div className={site.body}>
            <div className={styles.proof}>
              <div className={styles.proofHead}>
                <div>
                  <span className={styles.proofLabel}>Run record</span>
                  <h3>One exact input, two hooks</h3>
                </div>
                <span className={styles.proofStamp}>{run.source}</span>
              </div>
              <table className={`${styles.proofTable} ${styles.stack}`}>
                <caption>
                  {run.trade}. Amounts in DEMB base units (18 decimals). Local Anvil values, not live protocol data.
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
                    <td className={styles.numeric} data-label="Base units">
                      <Digits value={run.baseline} />
                    </td>
                    <td data-label="Result">What the pool would deliver at the 0.3% maximum fee</td>
                  </tr>
                  <tr>
                    <td>Bound</td>
                    <td className={styles.numeric} data-label="Base units">
                      <Digits value={run.bound} />
                    </td>
                    <td data-label="Result">{run.hallmark.maxExtraBps0to1} bp below the baseline, rounded down</td>
                  </tr>
                  <tr>
                    <td>steady (takes 10 bp)</td>
                    <td className={styles.numeric} data-label="Base units">
                      <Digits value={run.steady.amount} />
                    </td>
                    <td data-label="Result">
                      <Status tone="ok">Executed</Status>
                    </td>
                  </tr>
                  <tr>
                    <td>bait (takes 75 bp)</td>
                    <td className={styles.numeric} data-label="Base units">
                      <Digits value={run.bait.amount} />
                    </td>
                    <td data-label="Result">
                      <Status tone="bad">Violation recorded</Status>
                    </td>
                  </tr>
                </tbody>
              </table>
              <p className={styles.proofNote}>
                bait is {run.bait.pastBoundBps} bp past the bound. The swap was undone, nothing was delivered, and the
                violation was recorded.
              </p>
            </div>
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
            <span className={styles.sectionLabel}>06 / the evidence</span>
            <h2 id="evidence">Evidence and status</h2>
            <p>Claims trace to tests, review documents and the deployment record.</p>
          </div>
          <div className={`${site.body} ${styles.evidence}`}>
            <div className={styles.evidenceGrid}>
              <div>
                <span className={styles.evidenceValue}>217,988</span>
                <span className={styles.evidenceLabel}>swaps compared with the PoolManager</span>
              </div>
              <div>
                <span className={styles.evidenceValue}>0</span>
                <span className={styles.evidenceLabel}>mismatches in that comparison</span>
              </div>
              <div>
                <span className={styles.evidenceValue}>18</span>
                <span className={styles.evidenceLabel}>named protocol invariants</span>
              </div>
              <div>
                <span className={styles.evidenceValue}>0</span>
                <span className={styles.evidenceLabel}>public deployments</span>
              </div>
            </div>
            <ul className={styles.evidenceList}>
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
                <strong>Deployment.</strong> Deployed on Sepolia, a public test network, under <code>assay.eth</code>.
                Nothing is deployed on Ethereum mainnet.
              </li>
            </ul>
            <p className={styles.evidenceNote}>Read the full scope on the <Link href="/security">security page</Link>.</p>
          </div>
        </section>

        <section className={styles.close} aria-labelledby="start">
          <div className={styles.closeInner}>
            <p className={styles.sectionLabelLight}>07 / start here</p>
            <h2 id="start">Read the mechanism. Then use the instrument.</h2>
            <p>
              The documentation goes from the baseline formula to the full failure model. The application shows the
              contracts working on a local deployment.
            </p>
            <div className={styles.closeActions}>
              <ButtonLink href="/docs">Read the documentation</ButtonLink>
              <ButtonLink href="/app" variant="secondary">
                Open the app
              </ButtonLink>
            </div>
            <div className={styles.closeLinks}>
              <Link href="/protocol">Protocol components</Link>
              <Link href="/how-it-works">How it works</Link>
              <Link href="/security">Security and scope</Link>
            </div>
          </div>
        </section>
      </div>
    </>
  );
}
