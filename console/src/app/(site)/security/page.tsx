import type { Metadata } from "next";
import Link from "next/link";
import site from "../site.module.css";

export const metadata: Metadata = { title: "Security and scope" };

const scope = [
  ["Single-hop swaps through AssayRouter", "Multi-hop routes, and swaps through any other router"],
  ["Pools of two standard ERC-20 tokens", "Native ETH pairs; fee-on-transfer and rebasing tokens"],
  ["Exact input and exact output", "Partial fills"],
  ["Hooks without the three rejected permissions", "Custom-curve hooks (beforeSwapReturnDelta) and liquidity return-delta hooks"],
  ["Swaps within 256 meter steps and 64 tick crossings", "Larger swaps, which are refused"],
] as const;

const reviews = [
  ["M2.6 security review", "CurveMeter, router, registry and vault"],
  ["M2.6 permission analysis", "Hook permission scope (led to rejecting three permissions)"],
  ["M2.6 remediation review", "Fixes from the security review"],
  ["M3 independent review", "ENS integration"],
  ["M3 resolver review", "AssayResolver records and forwarding"],
  ["M4.1 deployment review", "Deployment script and procedure"],
] as const;

export default function SecurityPage() {
  return (
    <div className={site.page}>
      <header className={site.header}>
        <p className={site.eyebrow}>Security</p>
        <h1 className={site.h1}>What is guaranteed, what is not, and the evidence</h1>
        <p className={site.lede}>
          Assay&apos;s guarantee is narrow on purpose. This page states its scope, what it trusts, how it has been
          checked, and the risks that remain.
        </p>
      </header>

      <section className={site.section} aria-labelledby="scope">
        <div className={site.sectionHead}>
          <h2 id="scope">Scope</h2>
          <p>Swaps outside the supported column are not guarded.</p>
        </div>
        <div className={site.body}>
          <div className={site.tableScroll} role="group" aria-label="Table, scrolls horizontally on narrow screens" tabIndex={0}>
<table className={site.table}>
            <thead>
              <tr>
                <th scope="col">Supported</th>
                <th scope="col">Not supported in this version</th>
              </tr>
            </thead>
            <tbody>
              {scope.map(([yes, no]) => (
                <tr key={yes}>
                  <td>{yes}</td>
                  <td>{no}</td>
                </tr>
              ))}
            </tbody>
          </table>
</div>
        </div>
      </section>

      <section className={site.section} aria-labelledby="guarantees">
        <div className={site.sectionHead}>
          <h2 id="guarantees">Guarantees</h2>
          <p>Stated as protocol invariants, each covered by named tests.</p>
        </div>
        <div className={`${site.body} ${site.prose}`}>
          <ul>
            <li>A guarded swap either settles within the bound and the trader&apos;s own limit, or moves no tokens.</li>
            <li>
              A violation is recorded only after a clean, complete measurement. No hook revert, out-of-gas, meter limit,
              partial fill or malformed return data can produce one.
            </li>
            <li>A pool whose fee exceeds the hallmark never records a violation against the hook.</li>
            <li>A loosened hallmark never applies before its two-day delay; a tightening applies at once.</li>
            <li>A frozen bond can never be withdrawn by the operator. At most 20% goes to reporters; the rest is burned.</li>
            <li>The hook&apos;s pinned code hash is checked on every guarded swap.</li>
            <li>No address, including the deployer, can change the wiring between contracts after deployment.</li>
            <li>Every Assay record served through ENS is computed from contract state at read time. Nobody can write one.</li>
          </ul>
        </div>
      </section>

      <section className={site.section} aria-labelledby="trust">
        <div className={site.sectionHead}>
          <h2 id="trust">Trust assumptions</h2>
        </div>
        <div className={`${site.body} ${site.prose}`}>
          <ul>
            <li>The Uniswap v4 PoolManager behaves as its source code at the pinned version.</li>
            <li>The ENS v2 contracts behave as observed during development.</li>
            <li>The deployer is trusted only during deployment and the one-time wiring. There is no admin afterwards.</li>
            <li>Hooks, tokens, traders, operators and reporters are untrusted.</li>
            <li>CurveMeter is correct within the supported scope and limits. Differential testing supports this: 217,988 swaps compared with the PoolManager, 0 mismatches.</li>
          </ul>
        </div>
      </section>

      <section className={site.section} aria-labelledby="reviews">
        <div className={site.sectionHead}>
          <h2 id="reviews">Reviews</h2>
          <p>
            All reviews are internal, performed by AI agents from the same model family that wrote the code. No
            external audit has been performed.
          </p>
        </div>
        <div className={site.body}>
          <div className={site.tableScroll} role="group" aria-label="Table, scrolls horizontally on narrow screens" tabIndex={0}>
<table className={site.table}>
            <caption>
              Published in the repository&apos;s{" "}
              <a href="https://github.com/U-GOD/assay-protocol/tree/main/docs/reviews">review folder</a>.
            </caption>
            <thead>
              <tr>
                <th scope="col">Review</th>
                <th scope="col">Subject</th>
              </tr>
            </thead>
            <tbody>
              {reviews.map(([name, subject]) => (
                <tr key={name}>
                  <td>{name}</td>
                  <td>{subject}</td>
                </tr>
              ))}
            </tbody>
          </table>
</div>
        </div>
      </section>

      <section className={site.section} aria-labelledby="risks">
        <div className={site.sectionHead}>
          <h2 id="risks">Known risks</h2>
        </div>
        <div className={`${site.body} ${site.prose}`}>
          <ul>
            <li>A defect in CurveMeter would cause false violations. This is the main residual risk.</li>
            <li>A hook can behave honestly toward AssayRouter and differently toward other routers. Assay does not detect this.</li>
            <li>Operators of dynamic-fee hooks must cap their own fees in code; otherwise outside activity could push the fee above the hallmark.</li>
            <li>If the parent ENS name expired, hook names would stop resolving, and after the grace period another party could register the name and serve forged records that only canonical checks reject.</li>
            <li>CurveMeter is licensed BUSL-1.1 until 2027-06-15, which limits commercial reuse of that file.</li>
          </ul>
          <p>There is no disclosure policy yet. Assay is deployed only on Sepolia, a test network; nothing is deployed on Ethereum mainnet.</p>
        </div>
      </section>

      <section className={site.section} aria-labelledby="read-more">
        <div className={site.sectionHead}>
          <h2 id="read-more">In the documentation</h2>
        </div>
        <div className={`${site.body} ${site.prose}`}>
          <ul>
            <li>
              <Link href="/docs/security/threat-model">Threat model</Link>
            </li>
            <li>
              <Link href="/docs/security/assumptions">Assumptions</Link>
            </li>
            <li>
              <Link href="/docs/security/limitations">Known limitations</Link>
            </li>
            <li>
              <Link href="/docs/requirements">Requirements for hooks, pools, tokens and swaps</Link>
            </li>
          </ul>
        </div>
      </section>
    </div>
  );
}
