import type { Metadata } from "next";
import Link from "next/link";
import { ArchitectureDiagram } from "@/components/ArchitectureDiagram";
import site from "../site.module.css";

export const metadata: Metadata = { title: "Protocol" };

const components = [
  ["AssayRouter", "Checks that the hook is guardable, computes the baseline, runs the swap in a measured frame, compares the result with the bound, settles or undoes the swap, and reports violations.", "Only transiently, during settlement"],
  ["CurveMeter", "A library inside the router. Computes exactly what the pool's concentrated-liquidity curve would deliver at a given fee, reading PoolManager state. Licensed BUSL-1.1 because it derives from v4-core.", "No"],
  ["AssayRegistry", "Binds each hook to its label, operator and code hash. Stores hallmarks and their timelock, runs the status machine, and owns the parent ENS name as its subregistry.", "No"],
  ["BondVault", "Holds operators' native ETH bonds. Handles unbonding, freezing on a violation, the reporter's bounty, burning and claims.", "Yes"],
  ["AssayResolver", "Answers ENS queries for hook names with records computed from registry and vault state at read time. Nobody can write them.", "No"],
  ["Review resolver", "An ENS resolver where reviewers publish text records about hooks. Informational: no protocol logic reads them.", "No"],
] as const;

const parameters = [
  ["Hallmark timelock", "2 days", "Delay before a loosened hallmark takes effect. Tightening applies at once."],
  ["Reinstatement delay", "2 days", "Minimum time a suspended hook stays suspended."],
  ["Strikes to revoke", "3", "The third recorded violation revokes the hook permanently."],
  ["Minimum bond", "0.05 ETH", "Test network value, set at deployment."],
  ["Unbonding delay", "3 days", "Wait between starting to unbond and withdrawing."],
  ["Bounty delay", "1 day", "Wait after a violation before anyone can settle the frozen bond."],
  ["Reporter bounty", "20%", "Share of a frozen bond paid to the reporter. The rest is burned, locked in the vault."],
  ["Meter step limit", "256", "Maximum computation steps in one baseline. Larger swaps are refused, not slashed."],
  ["Meter crossing limit", "64", "Maximum initialized ticks crossed in one baseline."],
] as const;

export default function ProtocolPage() {
  return (
    <div className={site.page}>
      <header className={site.header}>
        <p className={site.eyebrow}>Protocol</p>
        <h1 className={site.h1}>Four contracts around an unmodified PoolManager</h1>
        <p className={site.lede}>
          Assay adds no code to Uniswap v4 itself. A router measures swaps, a registry records declarations and
          outcomes, a vault holds bonds, and a resolver publishes the results through ENS. After deployment no address
          can change how they are wired.
        </p>
      </header>

      <section className={site.section} aria-labelledby="diagram">
        <div className={site.sectionHead}>
          <h2 id="diagram">How the parts connect</h2>
          <p>Arrows point from caller to callee.</p>
        </div>
        <div className={site.body}>
          <ArchitectureDiagram />
        </div>
      </section>

      <section className={site.section} aria-labelledby="components">
        <div className={site.sectionHead}>
          <h2 id="components">Components</h2>
        </div>
        <div className={site.body}>
          <div className={site.tableScroll} role="group" aria-label="Table, scrolls horizontally on narrow screens" tabIndex={0}>
<table className={site.table}>
            <thead>
              <tr>
                <th scope="col">Component</th>
                <th scope="col">Responsibility</th>
                <th scope="col">Holds value</th>
              </tr>
            </thead>
            <tbody>
              {components.map(([name, role, value]) => (
                <tr key={name}>
                  <td>{name}</td>
                  <td>{role}</td>
                  <td>{value}</td>
                </tr>
              ))}
            </tbody>
          </table>
</div>
        </div>
      </section>

      <section className={site.section} aria-labelledby="parameters">
        <div className={site.sectionHead}>
          <h2 id="parameters">Parameters</h2>
          <p>Fixed in the contracts or set once at deployment. None can be changed afterwards.</p>
        </div>
        <div className={site.body}>
          <div className={site.tableScroll} role="group" aria-label="Table, scrolls horizontally on narrow screens" tabIndex={0}>
<table className={site.table}>
            <thead>
              <tr>
                <th scope="col">Parameter</th>
                <th scope="col">Value</th>
                <th scope="col">Meaning</th>
              </tr>
            </thead>
            <tbody>
              {parameters.map(([name, value, meaning]) => (
                <tr key={name}>
                  <td>{name}</td>
                  <td className={site.numeric}>{value}</td>
                  <td>{meaning}</td>
                </tr>
              ))}
            </tbody>
          </table>
</div>
        </div>
      </section>

      <section className={site.section} aria-labelledby="read-more">
        <div className={site.sectionHead}>
          <h2 id="read-more">In the documentation</h2>
        </div>
        <div className={`${site.body} ${site.prose}`}>
          <ul>
            <li>
              <Link href="/docs/architecture/overview">Architecture overview</Link>
            </li>
            <li>
              <Link href="/docs/architecture/contracts">Contracts and constructor parameters</Link>
            </li>
            <li>
              <Link href="/docs/reference/parameters">Parameters</Link>
            </li>
            <li>
              <Link href="/docs/developers/devstack">Run the contracts locally with DevStack</Link>
            </li>
          </ul>
        </div>
      </section>
    </div>
  );
}
