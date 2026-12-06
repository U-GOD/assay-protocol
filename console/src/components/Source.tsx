import styles from "./Source.module.css";

const text = {
  local: "Local Anvil values from DevStack. Valid only on a fresh local chain, not on any public network.",
  example: "Example values for illustration. Not measured and not protocol data.",
  planned: "Planned. Described here so integrators can prepare; it does not exist yet.",
  sepolia: "The public deployment is on Sepolia, a test network (chain 11155111). Nothing is deployed on Ethereum mainnet.",
} as const;

/** States where the values or features on a page come from, so local, example and live data are never confused. */
export function Source({ kind }: { kind: keyof typeof text }) {
  return (
    <p className={`${styles.source} ${styles[kind]}`}>
      <span className={styles.label}>{kind === "local" ? "Local data" : kind === "example" ? "Example" : kind === "planned" ? "Planned" : "Sepolia"}</span>
      {text[kind]}
    </p>
  );
}
