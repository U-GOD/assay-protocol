"use client";

import Link from "next/link";
import { useId, useState } from "react";
import { HallmarkMark } from "@/components/HallmarkMark";
import { formatEth, formatUtc } from "@/components/format";
import { Status } from "@/components/Status";
import type { HookStatus } from "@/protocol/boundary";
import { useProtocolState, useRead } from "../data";
import { AddressText, Empty, Loading, PageHead, ReadAt, ReadError, Unavailable } from "../ui";
import styles from "../app.module.css";
import { filterHooks, type HookFilter, noFilter, type Sort, type SortKey, sortHooks, statusTone, statusWord } from "./select";

const sortWords: Record<SortKey, [string, string]> = {
  name: ["A to Z", "Z to A"],
  strikes: ["fewest first", "most first"],
  bond: ["smallest first", "largest first"],
};

export function HookList() {
  const state = useProtocolState();
  const hooks = useRead(["hooks"], (p) => p.listHooks());
  const [filter, setFilter] = useState<HookFilter>(noFilter);
  const [sort, setSort] = useState<Sort>({ key: "name", descending: false });
  const id = useId();

  const intro = "Every hook registered with Assay on this network, with its status, declared hallmark and bond.";
  if (state.status === "none") {
    return (
      <>
        <PageHead title="Hooks" label="Hook registry">{intro}</PageHead>
        <Unavailable />
      </>
    );
  }
  if (hooks.isError) {
    return (
      <>
        <PageHead title="Hooks" label="Hook registry">{intro}</PageHead>
        <ReadError error={hooks.error} retry={() => void hooks.refetch()} />
      </>
    );
  }
  if (!hooks.data) {
    return (
      <>
        <PageHead title="Hooks" label="Hook registry">{intro}</PageHead>
        <Loading label="Reading the registry." rows={6} />
      </>
    );
  }
  if (hooks.data.length === 0) {
    return (
      <>
        <PageHead title="Hooks" label="Hook registry">{intro}</PageHead>
        <Empty title="No hooks registered yet">
          Hooks appear here after their operator calls <code>register</code> on this network. Operators can start with{" "}
          <Link href="/docs/operators/prepare">Prepare your hook</Link>.
        </Empty>
      </>
    );
  }

  const shown = sortHooks(filterHooks(hooks.data, filter), sort);
  const filtered = filter.status !== "all" || filter.guardableOnly || filter.pendingOnly;
  const toggleSort = (key: SortKey) =>
    setSort((s) => (s.key === key ? { key, descending: !s.descending } : { key, descending: key !== "name" }));
  const header = (key: SortKey, label: string, numeric = false) => {
    const active = sort.key === key;
    return (
      <th
        scope="col"
        className={numeric ? styles.num : undefined}
        aria-sort={active ? (sort.descending ? "descending" : "ascending") : undefined}
      >
        <button type="button" className={styles.sortButton} onClick={() => toggleSort(key)}>
          {label}
        </button>
        {active ? <span className={styles.sortState}> ({sortWords[key][sort.descending ? 1 : 0]})</span> : null}
      </th>
    );
  };

  return (
    <>
      <PageHead title="Hooks" label="Hook registry" meta={<ReadAt data={hooks.data[0]!} />}>
        {intro}
      </PageHead>

      <form className={styles.filters} aria-label="Filter hooks" onSubmit={(e) => e.preventDefault()}>
        <div className={styles.field}>
          <label htmlFor={`${id}-status`}>Status</label>
          <select
            id={`${id}-status`}
            value={filter.status}
            onChange={(e) => setFilter({ ...filter, status: e.target.value as HookStatus | "all" })}
          >
            <option value="all">Any status</option>
            {(Object.keys(statusWord) as HookStatus[]).map((s) => (
              <option key={s} value={s}>
                {statusWord[s]}
              </option>
            ))}
          </select>
        </div>
        <label className={styles.check}>
          <input
            type="checkbox"
            checked={filter.guardableOnly}
            onChange={(e) => setFilter({ ...filter, guardableOnly: e.target.checked })}
          />
          Guardable now
        </label>
        <label className={styles.check}>
          <input
            type="checkbox"
            checked={filter.pendingOnly}
            onChange={(e) => setFilter({ ...filter, pendingOnly: e.target.checked })}
          />
          Loosening queued
        </label>
        {filtered ? (
          <button type="button" className={styles.button} onClick={() => setFilter(noFilter)}>
            Clear filters
          </button>
        ) : null}
      </form>

      <p className={styles.count} role="status">
        {shown.length === hooks.data.length
          ? `${shown.length} hooks`
          : `${shown.length} of ${hooks.data.length} hooks match these filters`}
      </p>

      {shown.length === 0 ? (
        <Empty title="No hooks match these filters">Clear one of the filters above to see more hooks.</Empty>
      ) : (
        <table className={`${styles.table} ${styles.stack}`}>
          <caption className="visually-hidden">Registered hooks. Column headers with buttons sort the table.</caption>
          <thead>
            <tr>
              {header("name", "Hook")}
              <th scope="col">Status</th>
              <th scope="col">Hallmark</th>
              {header("strikes", "Strikes", true)}
              {header("bond", "Bond", true)}
            </tr>
          </thead>
          <tbody>
            {shown.map((h) => (
              <tr key={h.hook}>
                <th scope="row" data-label="Hook">
                  <span>
                    <Link href={`/app/hooks/${h.hook}`} className={styles.primary}>
                      {h.name ?? h.label}
                    </Link>
                    <span className={`${styles.sub} ${styles.muted}`}>
                      <AddressText value={h.hook} />
                    </span>
                  </span>
                </th>
                <td data-label="Status">
                  <span>
                    <Status tone={statusTone[h.status]}>{statusWord[h.status]}</Status>
                    <span className={`${styles.sub} ${styles.muted}`}>{h.guardable ? "Guardable now" : "Not guardable"}</span>
                  </span>
                </td>
                <td data-label="Hallmark">
                  {h.activeHallmark ? (
                    <span>
                      <HallmarkMark hallmark={h.activeHallmark} />
                      {h.pendingLoosening ? (
                        <span className={`${styles.sub} ${styles.warnText}`}>
                          Loosening to v{h.pendingLoosening.hallmark.version} applies {formatUtc(h.pendingLoosening.eta)}
                        </span>
                      ) : null}
                    </span>
                  ) : (
                    <span className={styles.muted}>None in force while {statusWord[h.status].toLowerCase()}</span>
                  )}
                </td>
                <td className={styles.num} data-label="Strikes">
                  {h.strikes}
                </td>
                <td className={styles.num} data-label="Bond">
                  {formatEth(h.bondWei)}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <p className={styles.note}>
        Bond is the amount that currently counts toward guardability; a frozen or withdrawable bond shows as 0. A
        hallmark is the operator&apos;s declaration, not a measurement.
      </p>
    </>
  );
}
