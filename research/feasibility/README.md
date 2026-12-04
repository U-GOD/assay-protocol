# Archived feasibility spikes (G1, G3)

These files are the exact sources and logs from the disposable feasibility spikes run on 2026-12-03, before the repository existed. They are preserved as evidence. They are not built, not tested by CI, and not production code.

- `g1/`: CurveMeter differential spike. Summary and analysis: `docs/feasibility/G1-curvemeter.md`.
- `g3/`: ENSv2 Sepolia fork spike. Summary and analysis: `docs/feasibility/G3-ensv2.md`.

Notes:

- The `foundry.toml` files reference the spike's own directory layout (`lib/v4-core` for G1, `../g1/lib` for G3). To re-run, copy a spike directory out of the repository and provide v4-core at `bea7f6d1c11cd5dc4f0d5151ffa37a1c239feee6`.
- `CurveMeterSpike.sol` contains `quoteM`, which applies deliberate mutations. These existed only as negative controls and must never be copied into production code.
- `G1Equivalence.t.sol` and `CurveMeterSpike.sol` derive from Uniswap v4-core `Pool.sol` (BUSL-1.1); non-production use only (see `docs/DECISIONS.md` D-004).
- G3 addresses inside `G3Fork.t.sol` are the live set at block 12265490; `docs/DEPLOYMENTS.md` is authoritative.
