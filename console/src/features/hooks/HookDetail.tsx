"use client";

import Link from "next/link";
import { HallmarkMark, formatPips } from "@/components/HallmarkMark";
import { formatEth, formatUtc, isAddressFormat } from "@/components/format";
import { Status } from "@/components/Status";
import type { Address, PoolInfo } from "@/protocol/boundary";
import { EventTable } from "../activity/EventTable";
import { useProtocolState, useRead } from "../data";
import { AddressText, Empty, Loading, PageHead, Panel, ReadAt, ReadError, Readout, Unavailable } from "../ui";
import styles from "../app.module.css";
import { hookNotices } from "./notices";
import { statusTone, statusWord } from "./select";

const unsupportedWord: Record<NonNullable<PoolInfo["unsupportedReason"]>, string> = {
  "native-currency": "Not guarded: native ETH pair",
  "static-fee-above-hallmark": "Not guarded: static fee above the hallmark",
  "hook-not-guardable": "Not guarded: the hook is not guardable",
};

function Back() {
  return (
    <p className={styles.back}>
      <Link href="/app/hooks">All hooks</Link>
    </p>
  );
}

export function HookDetail({ address }: { address: string }) {
  const state = useProtocolState();
  if (state.status === "none") {
    return (
      <>
        <Back />
        <PageHead title="Hook" label="Hook dossier" />
        <Unavailable />
      </>
    );
  }
  if (!isAddressFormat(address)) {
    return (
      <>
        <Back />
        <PageHead title="Not a hook address" label="Hook dossier" />
        <Empty title="This is not an address">
          A hook page address ends in a 20-byte hex address, for example /app/hooks/0x… with 40 hex digits. Find hooks
          in the <Link href="/app/hooks">list of hooks</Link>.
        </Empty>
      </>
    );
  }
  return <Detail address={address} />;
}

function Detail({ address }: { address: Address }) {
  const key = address.toLowerCase();
  const network = useRead(["network"], (p) => p.getNetwork());
  const hook = useRead(["hook", key], (p) => p.getHook(address));
  const pools = useRead(["pools", key], (p) => p.listPools({ hook: address }));
  const reviews = useRead(["reviews", key], (p) => p.getReviews(address));
  const events = useRead(["events", "hook", key], (p) => p.listEvents({ hook: address }));

  const failed = hook.isError ? hook : network.isError ? network : null;
  if (failed) {
    return (
      <>
        <Back />
        <PageHead title="Hook" label="Hook dossier" />
        <ReadError error={failed.error} retry={() => void failed.refetch()} />
      </>
    );
  }
  if (hook.data === undefined || !network.data) {
    return (
      <>
        <Back />
        <PageHead title="Hook" label="Hook dossier" />
        <Loading label="Reading the registry and the bond vault." rows={6} />
      </>
    );
  }
  if (hook.data === null) {
    return (
      <>
        <Back />
        <PageHead title="No hook registered at this address" label="Hook dossier" />
        <Empty title="Not registered with Assay">
          <AddressText value={address} full /> has no record in the registry on this network. A contract can still be a
          Uniswap v4 hook without being registered; the router refuses unregistered hooks.
        </Empty>
      </>
    );
  }

  const h = hook.data;
  const n = network.data;
  const notices = hookNotices(h);

  return (
    <>
      <Back />
      <PageHead
        label="Hook dossier"
        title={h.name ?? h.label}
        meta={
          <>
            <p className={styles.identity}>
              <Status tone={statusTone[h.status]}>{statusWord[h.status]}</Status>
              <span>{h.guardable ? "Guardable now" : "Not guardable"}</span>
              <AddressText value={h.hook} copy />
            </p>
            <ReadAt data={h} />
          </>
        }
      />

      <section aria-label="State of this hook">
        {notices.map((x) => (
          <div key={x.title} className={`${styles.notice} ${styles[x.tone]}`}>
            <h2>{x.title}</h2>
            <p>{x.text}</p>
          </div>
        ))}
      </section>

      <div className={styles.grid}>
        <Panel id="hallmark" title="Declared hallmark">
          {h.activeHallmark ? (
            <HallmarkMark hallmark={h.activeHallmark} />
          ) : (
            <p className={styles.muted}>No hallmark is in force while the hook is {statusWord[h.status].toLowerCase()}.</p>
          )}
          {h.pendingLoosening ? (
            <div className={styles.pending}>
              <HallmarkMark hallmark={h.pendingLoosening.hallmark} pending />
              <p className={styles.note}>Queued loosening. Applies {formatUtc(h.pendingLoosening.eta)}.</p>
            </div>
          ) : null}
          <p className={styles.note}>
            A hallmark is a declaration, not a measurement. Guarded swaps are measured against it.{" "}
            <Link href="/docs/concepts/hallmarks">Hallmarks</Link>
          </p>
        </Panel>

        <Panel id="bond" title="Bond">
          <Readout
            caption="Bond of this hook"
            rows={[
              { quantity: "Bond that counts", source: "BondVault isBonded", value: formatEth(h.bondWei) },
              { quantity: "Bond held", source: "BondVault bondOf", value: formatEth(h.bond.amountWei) },
            ]}
          />
          <dl className={`${styles.facts} ${styles.factsSpaced}`}>
            {h.bond.unbondingAt !== undefined ? (
              <>
                <dt>Unbonding started</dt>
                <dd>{formatUtc(h.bond.unbondingAt)}</dd>
              </>
            ) : null}
            {h.bond.withdrawableAt !== undefined ? (
              <>
                <dt>Withdrawable from</dt>
                <dd>{formatUtc(h.bond.withdrawableAt)}</dd>
              </>
            ) : null}
            {h.bond.frozenAt !== undefined ? (
              <>
                <dt>Frozen at</dt>
                <dd>{formatUtc(h.bond.frozenAt)}</dd>
              </>
            ) : null}
            {h.bond.settleableAt !== undefined ? (
              <>
                <dt>Settleable from</dt>
                <dd>{formatUtc(h.bond.settleableAt)}</dd>
              </>
            ) : null}
            {h.bond.reporter ? (
              <>
                <dt>Reporter</dt>
                <dd>
                  <AddressText value={h.bond.reporter} copy />
                </dd>
              </>
            ) : null}
          </dl>
        </Panel>
      </div>

      <Panel id="identity" title="Identity">
        <dl className={styles.facts}>
          <dt>Label</dt>
          <dd>{h.label}</dd>
          <dt>ENS name</dt>
          <dd>
            {!n.ens
              ? "ENS names are not available on this network."
              : h.name
                ? `${h.name}${h.canonical ? (h.canonical.ok ? ", canonical check passed" : ", canonical check failed: do not rely on this name") : ""}`
                : "Not resolved"}
          </dd>
          <dt>Hook address</dt>
          <dd>
            <AddressText value={h.hook} full copy />
          </dd>
          <dt>Operator</dt>
          <dd>
            <AddressText value={h.operator} full copy />
          </dd>
          <dt>Code hash</dt>
          <dd>
            <AddressText value={h.codeHash} full />
            <span className={styles.sub}>{h.codeMatches ? "Matches the code at the address" : "Does not match the code at the address"}</span>
          </dd>
          <dt>Permissions</dt>
          <dd>{h.permissions.flags.length ? h.permissions.flags.join(", ") : "None"}</dd>
          <dt>Strikes</dt>
          <dd>{h.strikes} of 3</dd>
          <dt>Records resolver</dt>
          <dd>{h.recordsResolver ? <AddressText value={h.recordsResolver} full /> : "None set"}</dd>
        </dl>
      </Panel>

      <Panel id="pools" title="Pools" meta={pools.data ? <ReadAt data={n} /> : null}>
        {pools.isError ? (
          <ReadError error={pools.error} retry={() => void pools.refetch()} />
        ) : !pools.data ? (
          <Loading label="Reading pools that use this hook." rows={3} />
        ) : pools.data.length === 0 ? (
          <Empty title="No pools use this hook yet">Pools appear here once someone initializes one with this hook.</Empty>
        ) : (
          <table className={`${styles.table} ${styles.stack}`}>
            <caption className="visually-hidden">Pools that use this hook</caption>
            <thead>
              <tr>
                <th scope="col">Pair</th>
                <th scope="col">LP fee</th>
                <th scope="col" className={styles.num}>
                  Tick spacing
                </th>
                <th scope="col">Guarded swaps</th>
                <th scope="col">Pool id</th>
              </tr>
            </thead>
            <tbody>
              {pools.data.map((p) => (
                <tr key={p.poolId}>
                  <th scope="row" data-label="Pair">
                    {p.currency0.symbol} / {p.currency1.symbol}
                  </th>
                  <td data-label="LP fee">{p.fee.dynamic ? "Dynamic, set by the hook" : formatPips(p.fee.staticPips ?? 0)}</td>
                  <td className={styles.num} data-label="Tick spacing">
                    {p.tickSpacing}
                  </td>
                  <td data-label="Guarded swaps">
                    {p.supported ? <Link href={`/app/swap?pool=${p.poolId}`}>Supported, make a guarded swap</Link> : unsupportedWord[p.unsupportedReason ?? "hook-not-guardable"]}
                  </td>
                  <td data-label="Pool id">
                    <code className={styles.hash} title={p.poolId}>
                      {`${p.poolId.slice(0, 6)}…${p.poolId.slice(-4)}`}
                    </code>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </Panel>

      <Panel id="reviews" title="Reviews" meta={reviews.data && n.contracts.reviewResolver ? <ReadAt data={n} /> : null}>
        {!n.contracts.reviewResolver ? (
          <p>No review resolver is configured on this network, so there are no reviews to read.</p>
        ) : reviews.isError ? (
          <ReadError error={reviews.error} retry={() => void reviews.refetch()} />
        ) : !reviews.data ? (
          <Loading label="Reading reviews." rows={2} />
        ) : reviews.data.length === 0 ? (
          <p>No reviewer has published a review of this hook.</p>
        ) : (
          <>
            <dl className={styles.reviews}>
              {reviews.data.map((r) => (
                <div key={r.reviewerId}>
                  <dt>{r.reviewerId}</dt>
                  <dd>{r.text}</dd>
                </div>
              ))}
            </dl>
            <p className={styles.note}>
              A review is one reviewer&apos;s statement, attached to the name rather than the code. Compare any code
              hash it mentions with the one above.
            </p>
          </>
        )}
      </Panel>

      <Panel id="activity" title="Activity" meta={events.data ? <ReadAt data={n} /> : null}>
        {events.isError ? (
          <ReadError error={events.error} retry={() => void events.refetch()} />
        ) : !events.data ? (
          <Loading label="Reading events for this hook." rows={4} />
        ) : events.data.length === 0 ? (
          <p>No events for this hook since the deployment block.</p>
        ) : (
          <EventTable events={events.data} labels={new Map()} showHook={false} caption={`Events for ${h.label}, newest first`} />
        )}
      </Panel>
    </>
  );
}
