"use client";

import Link from "next/link";
import { formatBlock, shortAddress } from "@/components/format";
import type { ProtocolEvent } from "@/protocol/boundary";
import styles from "../app.module.css";
import { eventDetail, eventTitle } from "./events";

/**
 * Protocol events as a table: block, event, hook, facts, transaction. `labels` maps lowercased hook addresses to
 * labels; `showHook` is off on a hook's own page.
 */
export function EventTable({
  events,
  labels,
  caption,
  showHook = true,
}: {
  events: readonly ProtocolEvent[];
  labels: ReadonlyMap<string, string>;
  caption: string;
  showHook?: boolean;
}) {
  return (
    <table className={`${styles.table} ${styles.stack}`}>
      <caption className="visually-hidden">{caption}</caption>
      <thead>
        <tr>
          <th scope="col" className={styles.num}>
            Block
          </th>
          <th scope="col">Event</th>
          {showHook ? <th scope="col">Hook</th> : null}
          <th scope="col">Details</th>
          <th scope="col">Transaction</th>
        </tr>
      </thead>
      <tbody>
        {events.map((e) => (
          <tr key={`${e.txHash}-${e.logIndex}`}>
            <td className={styles.num} data-label="Block">
              {formatBlock(e.blockNumber)}
            </td>
            <th scope="row" data-label="Event" className={e.type === "violation" ? styles.badText : undefined}>
              {eventTitle[e.type]}
            </th>
            {showHook ? (
              <td data-label="Hook">
                {e.hook ? (
                  <Link href={`/app/hooks/${e.hook}`} className={styles.nowrap}>{labels.get(e.hook.toLowerCase()) ?? shortAddress(e.hook)}</Link>
                ) : (
                  <span className={styles.muted}>Not tied to a hook</span>
                )}
              </td>
            ) : null}
            <td data-label="Details">{eventDetail(e)}</td>
            <td data-label="Transaction">
              <code className={styles.hash} title={e.txHash}>
                {shortAddress(e.txHash)}
              </code>
            </td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}
