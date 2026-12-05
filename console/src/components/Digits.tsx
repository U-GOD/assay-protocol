import { Fragment } from "react";
import { groupDigits } from "./format";

/** A long integer grouped in threes, allowed to wrap only after a comma, never inside a group. */
export function Digits({ value }: { value: bigint }) {
  const groups = groupDigits(value.toString()).split(",");
  return (
    <span style={{ overflowWrap: "normal", wordBreak: "keep-all" }}>
      {groups.map((g, i) => (
        <Fragment key={i}>
          {g}
          {i < groups.length - 1 ? (
            <>
              ,<wbr />
            </>
          ) : null}
        </Fragment>
      ))}
    </span>
  );
}
