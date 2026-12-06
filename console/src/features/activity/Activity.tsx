"use client";

import { useId, useState } from "react";
import { formatBlock } from "@/components/format";
import { useProtocolState, useRead } from "../data";
import { Empty, Loading, PageHead, ReadAt, ReadError, Unavailable } from "../ui";
import styles from "../app.module.css";
import { EventTable } from "./EventTable";
import { eventGroups } from "./events";

const PAGE = 25;

export function Activity() {
  const state = useProtocolState();
  const network = useRead(["network"], (p) => p.getNetwork());
  const hooks = useRead(["hooks"], (p) => p.listHooks());
  const events = useRead(["events", "all"], (p) => p.listEvents());
  const [group, setGroup] = useState("all");
  const [hook, setHook] = useState("all");
  const [shown, setShown] = useState(PAGE);
  const id = useId();

  const intro = "Router, registry and bond vault events, newest first.";
  if (state.status === "none") {
    return (
      <>
        <PageHead title="Activity" label="Protocol ledger">{intro}</PageHead>
        <Unavailable />
      </>
    );
  }
  const failed = events.isError ? events : network.isError ? network : null;
  if (failed) {
    return (
      <>
        <PageHead title="Activity" label="Protocol ledger">{intro}</PageHead>
        <ReadError error={failed.error} retry={() => void failed.refetch()} />
      </>
    );
  }
  if (!events.data || !network.data) {
    return (
      <>
        <PageHead title="Activity" label="Protocol ledger">{intro}</PageHead>
        <Loading label="Reading protocol events from the deployment block." rows={8} />
      </>
    );
  }

  const n = network.data;
  const from = `Events since the deployment block, ${formatBlock(n.deploymentBlock)}.`;
  if (events.data.length === 0) {
    return (
      <>
        <PageHead title="Activity" label="Protocol ledger" meta={<ReadAt data={n} />}>
          {intro}
        </PageHead>
        <Empty title="No protocol events yet">Nothing has happened on this deployment. {from}</Empty>
      </>
    );
  }

  const labels = new Map((hooks.data ?? []).map((h) => [h.hook.toLowerCase(), h.label]));
  const types = eventGroups.find((g) => g.id === group)?.types;
  const matching = events.data.filter(
    (e) => (!types || types.includes(e.type)) && (hook === "all" || e.hook?.toLowerCase() === hook),
  );
  const visible = matching.slice(0, shown);
  const filtered = group !== "all" || hook !== "all";

  return (
    <>
      <PageHead title="Activity" label="Protocol ledger" meta={<ReadAt data={n} />}>
        {intro}
      </PageHead>

      <form className={styles.filters} aria-label="Filter events" onSubmit={(e) => e.preventDefault()}>
        <div className={styles.field}>
          <label htmlFor={`${id}-type`}>Event type</label>
          <select
            id={`${id}-type`}
            value={group}
            onChange={(e) => {
              setGroup(e.target.value);
              setShown(PAGE);
            }}
          >
            <option value="all">All events</option>
            {eventGroups.map((g) => (
              <option key={g.id} value={g.id}>
                {g.label}
              </option>
            ))}
          </select>
        </div>
        <div className={styles.field}>
          <label htmlFor={`${id}-hook`}>Hook</label>
          <select
            id={`${id}-hook`}
            value={hook}
            onChange={(e) => {
              setHook(e.target.value);
              setShown(PAGE);
            }}
          >
            <option value="all">All hooks</option>
            {(hooks.data ?? []).map((h) => (
              <option key={h.hook} value={h.hook.toLowerCase()}>
                {h.name ?? h.label}
              </option>
            ))}
          </select>
        </div>
        {filtered ? (
          <button
            type="button"
            className={styles.button}
            onClick={() => {
              setGroup("all");
              setHook("all");
            }}
          >
            Clear filters
          </button>
        ) : null}
      </form>

      <p className={styles.count} role="status">
        {filtered
          ? `${matching.length} of ${events.data.length} events match these filters.`
          : `${events.data.length} events.`}{" "}
        {from}
      </p>

      {matching.length === 0 ? (
        <Empty title="No events match these filters">Choose another event type or hook.</Empty>
      ) : (
        <>
          <EventTable events={visible} labels={labels} caption="Protocol events, newest first" />
          {matching.length > visible.length ? (
            <p className={styles.more}>
              <button type="button" className={styles.button} onClick={() => setShown((s) => s + PAGE)}>
                Show {Math.min(PAGE, matching.length - visible.length)} more
              </button>{" "}
              <span className={styles.muted}>
                Showing {visible.length} of {matching.length}
              </span>
            </p>
          ) : null}
        </>
      )}
      <p className={styles.note}>Swap and measurement amounts are in token base units, as the contracts record them.</p>
    </>
  );
}
