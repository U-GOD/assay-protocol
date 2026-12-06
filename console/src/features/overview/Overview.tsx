"use client";

import Link from "next/link";
import { formatBlock, formatEth } from "@/components/format";
import { Status } from "@/components/Status";
import type { NetworkInfo } from "@/protocol/boundary";
import { EventTable } from "../activity/EventTable";
import { useProtocolState, useRead } from "../data";
import { countByStatus, statusTone, statusWord } from "../hooks/select";
import { AddressText, Empty, Loading, PageHead, Panel, ReadAt, ReadError, Readout, Unavailable } from "../ui";
import styles from "../app.module.css";

const kindWord: Record<NetworkInfo["kind"], string> = {
  "local-isolated": "Local chain, isolated",
  "local-fork": "Local chain, forked from a public network",
  public: "Public network",
};

export function Overview() {
  const state = useProtocolState();
  const network = useRead(["network"], (p) => p.getNetwork());
  const hooks = useRead(["hooks"], (p) => p.listHooks());
  const totals = useRead(["totals"], (p) => p.getProtocolTotals());
  const events = useRead(["events", "latest"], (p) => p.listEvents({ limit: 8 }));

  if (state.status === "none") {
    return (
      <>
        <PageHead title="Overview" label="Network overview" />
        <Unavailable />
      </>
    );
  }
  if (network.isError) {
    return (
      <>
        <PageHead title="Overview" label="Network overview" />
        <ReadError error={network.error} retry={() => void network.refetch()} />
      </>
    );
  }
  if (!network.data) {
    return (
      <>
        <PageHead title="Overview" label="Network overview" />
        <Loading label="Reading the network and its deployment." />
      </>
    );
  }

  const n = network.data;
  const labels = new Map((hooks.data ?? []).map((h) => [h.hook.toLowerCase(), h.label]));

  return (
    <>
      <PageHead title="Overview" label="Network overview">
        Hooks, bonds and recent protocol events on {n.name}.
      </PageHead>

      <div className={styles.metrics} role="group" aria-label="Protocol state at a glance">
        <div className={styles.metric}>
          <span className={styles.metricLabel}>Hooks registered</span>
          <span className={styles.metricValue}>{hooks.data ? hooks.data.length : "—"}</span>
          <span className={styles.metricNote}>{hooks.data ? `${hooks.data.filter((h) => h.status === "active").length} active` : "Reading the registry"}</span>
        </div>
        <div className={styles.metric}>
          <span className={styles.metricLabel}>Guardable now</span>
          <span className={styles.metricValue}>{hooks.data ? hooks.data.filter((h) => h.guardable).length : "—"}</span>
          <span className={styles.metricNote}>Active, bonded, code matches</span>
        </div>
        <div className={styles.metric}>
          <span className={styles.metricLabel}>Bonds held</span>
          <span className={styles.metricValue}>{totals.data ? formatEth(totals.data.totalBondedWei) : "—"}</span>
          <span className={styles.metricNote}>Including frozen and unbonding</span>
        </div>
        <div className={styles.metric}>
          <span className={styles.metricLabel}>Bounties unclaimed</span>
          <span className={styles.metricValue}>{totals.data ? formatEth(totals.data.totalClaimableWei) : "—"}</span>
          <span className={styles.metricNote}>Credited to reporters after settlement</span>
        </div>
      </div>

      <div className={styles.grid}>
        <Panel id="hooks" title="Hooks" meta={hooks.data ? <ReadAt data={n} /> : null}>
          {hooks.isError ? (
            <ReadError error={hooks.error} retry={() => void hooks.refetch()} />
          ) : !hooks.data ? (
            <Loading label="Reading the registry." rows={4} />
          ) : hooks.data.length === 0 ? (
            <Empty title="No hooks registered yet">
              Hooks appear here after their operator calls <code>register</code> on this network.
            </Empty>
          ) : (
            <>
              <table className={styles.table}>
                <caption className="visually-hidden">Hooks by status</caption>
                <thead>
                  <tr>
                    <th scope="col">Status</th>
                    <th scope="col" className={styles.num}>
                      Hooks
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {countByStatus(hooks.data).map((row) => (
                    <tr key={row.status}>
                      <th scope="row">
                        <Status tone={statusTone[row.status]}>{statusWord[row.status]}</Status>
                      </th>
                      <td className={styles.num}>{row.count}</td>
                    </tr>
                  ))}
                  <tr>
                    <th scope="row">Guardable now</th>
                    <td className={styles.num}>{hooks.data.filter((h) => h.guardable).length}</td>
                  </tr>
                </tbody>
              </table>
              <p className={styles.note}>
                Guardable: active, bonded, and running the registered code. <Link href="/app/hooks">All hooks</Link>
              </p>
            </>
          )}
        </Panel>

        <Panel id="bonds" title="Bonds and bounties" meta={totals.data ? <ReadAt data={totals.data} /> : null}>
          {totals.isError ? (
            <ReadError error={totals.error} retry={() => void totals.refetch()} />
          ) : !totals.data ? (
            <Loading label="Reading the bond vault." rows={3} />
          ) : (
            <>
              <Readout
                caption="Bond vault totals"
                rows={[
                  { quantity: "Bonds held", source: "BondVault totalBonded", value: formatEth(totals.data.totalBondedWei) },
                  { quantity: "Bounties not yet claimed", source: "BondVault totalClaimable", value: formatEth(totals.data.totalClaimableWei) },
                  { quantity: "Burned", source: "BondVault burned", value: formatEth(totals.data.burnedWei) },
                ]}
              />
              <p className={styles.note}>
                Bonds held include frozen bonds and bonds being unbonded. Amounts are truncated, never rounded up.
              </p>
            </>
          )}
        </Panel>
      </div>

      <Panel id="latest" title="Latest activity" meta={events.data ? <ReadAt data={n} /> : null}>
        {events.isError ? (
          <ReadError error={events.error} retry={() => void events.refetch()} />
        ) : !events.data ? (
          <Loading label="Reading protocol events." rows={5} />
        ) : events.data.length === 0 ? (
          <Empty title="No protocol events yet">
            Nothing has happened on this deployment since block {formatBlock(n.deploymentBlock)}.
          </Empty>
        ) : (
          <>
            <EventTable events={events.data} labels={labels} caption="The eight most recent protocol events" />
            <p className={styles.note}>
              <Link href="/app/activity">All activity</Link>
            </p>
          </>
        )}
      </Panel>

      <Panel id="deployment" title="Deployment" meta={<ReadAt data={n} />}>
        <dl className={styles.facts}>
          <dt>Network</dt>
          <dd>
            {n.source === "fixture" ? `${n.name}, not a chain` : `${n.name}${n.kind === "public" ? `, ${kindWord[n.kind].toLowerCase()}` : ""}`}
          </dd>
          <dt>ENS names</dt>
          <dd>{n.ens ? `Available under ${n.parentName ?? "the Assay parent name"}` : "Not available on this network"}</dd>
          <dt>Deployment block</dt>
          <dd className="mono num">{formatBlock(n.deploymentBlock)}</dd>
          <dt>AssayRouter</dt>
          <dd>
            <AddressText value={n.contracts.router} full copy />
          </dd>
          <dt>AssayRegistry</dt>
          <dd>
            <AddressText value={n.contracts.registry} full copy />
          </dd>
          <dt>BondVault</dt>
          <dd>
            <AddressText value={n.contracts.vault} full copy />
          </dd>
        </dl>
      </Panel>
    </>
  );
}
