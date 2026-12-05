"use client";

import Link from "next/link";
import { useProtocolState, useRead } from "../data";
import { Empty, Loading, PageHead, ReadAt, ReadError, Unavailable } from "../ui";
import styles from "../app.module.css";

const intro = "Statements reviewers publish under hook names, through the review resolver.";

export function Reviews() {
  const state = useProtocolState();
  const network = useRead(["network"], (p) => p.getNetwork());
  const all = useRead(["reviews", "all"], async (p) => {
    const hooks = await p.listHooks();
    const lists = await Promise.all(hooks.map((h) => p.getReviews(h.hook)));
    return lists.flatMap((list, i) => list.map((r) => ({ review: r, hook: hooks[i]! })));
  });

  if (state.status === "none") {
    return (
      <>
        <PageHead title="Reviews">{intro}</PageHead>
        <Unavailable />
      </>
    );
  }
  const failed = network.isError ? network : all.isError ? all : null;
  if (failed) {
    return (
      <>
        <PageHead title="Reviews">{intro}</PageHead>
        <ReadError error={failed.error} retry={() => void failed.refetch()} />
      </>
    );
  }
  if (!network.data || (network.data.contracts.reviewResolver && !all.data)) {
    return (
      <>
        <PageHead title="Reviews">{intro}</PageHead>
        <Loading label="Reading reviews for every registered hook." rows={4} />
      </>
    );
  }

  const n = network.data;
  return (
    <>
      <PageHead title="Reviews" meta={<ReadAt data={n} />}>
        {intro}
      </PageHead>
      {!n.contracts.reviewResolver ? (
        <Empty title="No review resolver on this network">
          Reviews are published through a review resolver, and none is configured on this network.{" "}
          <Link href="/docs/concepts/reviews">How reviews work</Link>
        </Empty>
      ) : !all.data || all.data.length === 0 ? (
        <Empty title="No reviews published yet">
          No reviewer has published a review of any registered hook on this network.{" "}
          <Link href="/docs/concepts/reviews">How reviews work</Link>
        </Empty>
      ) : (
        <>
          <table className={`${styles.table} ${styles.stack} ${styles.spaced}`}>
            <caption className="visually-hidden">Published reviews</caption>
            <thead>
              <tr>
                <th scope="col">Hook</th>
                <th scope="col">Reviewer</th>
                <th scope="col">Review</th>
              </tr>
            </thead>
            <tbody>
              {all.data.map(({ review, hook }) => (
                <tr key={`${hook.hook}-${review.reviewerId}`}>
                  <th scope="row" data-label="Hook">
                    <Link href={`/app/hooks/${hook.hook}`} className={styles.nowrap}>
                      {hook.name ?? hook.label}
                    </Link>
                  </th>
                  <td data-label="Reviewer">
                    <code className={styles.hash}>{review.reviewerId}</code>
                  </td>
                  <td data-label="Review" className={styles.reviewText}>
                    {review.text}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          <p className={styles.note}>
            A review is one reviewer&apos;s statement, not a certification. It is attached to the hook&apos;s name, not
            its code: compare any code hash it mentions with the hook&apos;s page. No protocol logic reads reviews.
          </p>
        </>
      )}
    </>
  );
}
