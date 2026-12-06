#!/usr/bin/env bash
# Rehearses the whole M4.4 sequence (protocol phases 1 and 2, check, demo stack) on a local Anvil fork of Sepolia.
# Nothing is signed or sent to Sepolia:
#   - every forge and cast call goes to FORK_RPC, which must be a loopback Anvil (checked with anvil_nodeInfo);
#   - the deployer is impersonated on the fork, so no key or keystore is used;
#   - PARENT_SECRET is replaced by a fresh throwaway value, so the real secret is never read;
#   - manifests go to deployments/dry-run/ and broadcast logs to cache/, both ignored by git.
#
# Usage, from contracts/:
#   anvil --fork-url "$SEPOLIA_RPC_URL" --host 127.0.0.1 --port 8556 --silent      # terminal 1
#   set -a; source ../.env; set +a; script/sepolia-fork-rehearsal.sh               # terminal 2
# Optional: FORK_RPC (default http://127.0.0.1:8556), DEMO_TRADERS (default Anvil accounts 1 and 2),
# FORK_OPERATOR_BALANCE (wei, default 0.2 ETH: the balance the operator is given on the fork before the demo stack).
# Do not run it between the two live phases: it reuses forge's cache entries for Deploy.s.sol on chain 11155111.
set -euo pipefail
cd "$(dirname "$0")/.."

F="${FORK_RPC:-http://127.0.0.1:8556}"
case "$F" in http://127.0.0.1:* | http://localhost:*) ;; *) echo "FORK_RPC must be a loopback address" >&2; exit 1 ;; esac
cast rpc anvil_nodeInfo --rpc-url "$F" >/dev/null 2>&1 || { echo "$F is not an Anvil node" >&2; exit 1; }
[ "$(cast chain-id --rpc-url "$F")" = 11155111 ] || { echo "$F is not a fork of Sepolia" >&2; exit 1; }
: "${DEPLOYER:?DEPLOYER is required (source ../.env)}" "${PARENT_LABEL:?}" "${PARENT_DURATION:?}" "${REVIEW_ADMIN:?}"

PARENT_SECRET="0x$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')"
export PARENT_SECRET
export DEPLOYMENT_FILE=deployments/dry-run/sepolia-fork.json
export DEMO_FILE=deployments/dry-run/sepolia-fork-demo.json
export FOUNDRY_BROADCAST=cache/sepolia-fork-broadcast
export DEMO_OPERATOR="${DEMO_OPERATOR:-$DEPLOYER}"
export DEMO_TRADERS="${DEMO_TRADERS:-0x70997970C51812dc3A010C7d01b50e0d17dc79C8,0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC}"
rm -rf "$FOUNDRY_BROADCAST"

cast rpc anvil_impersonateAccount "$DEPLOYER" --rpc-url "$F" >/dev/null
cast rpc anvil_impersonateAccount "$DEMO_OPERATOR" --rpc-url "$F" >/dev/null
run() { forge script "$@" --rpc-url "$F" --unlocked --sender "$DEPLOYER" --broadcast --slow; }

echo "== preflight";        forge script script/Deploy.s.sol --tc Deploy --sig "preflight()" --rpc-url "$F" | grep -A9 "== Return =="
echo "== phase 1: commit";  run script/Deploy.s.sol --tc Deploy --sig "commit()" | grep -E "Estimated total gas|SUCCESS|Error"
cast rpc evm_increaseTime 61 --rpc-url "$F" >/dev/null && cast rpc evm_mine --rpc-url "$F" >/dev/null
echo "== phase 2";          run script/Deploy.s.sol --tc Deploy --sig "deployAndRegister()" | grep -E "Estimated total gas|SUCCESS|Error"
echo "== check";            forge script script/Deploy.s.sol --tc Deploy --sig "check()" --rpc-url "$F" | grep -A1 "== Return =="
echo "== demo stack"
# Two bonds at the 0.05 ETH minimum do not fit in the deployer's current balance. On the fork only, give the operator
# the balance it should be funded with on Sepolia (FORK_OPERATOR_BALANCE, wei, default 0.2 ETH), if it has less.
echo "operator balance on Sepolia state: $(cast balance "$DEMO_OPERATOR" --ether --rpc-url "$F") ETH"
want="${FORK_OPERATOR_BALANCE:-200000000000000000}"
if python3 -c "import sys; sys.exit(0 if int(sys.argv[1]) < int(sys.argv[2]) else 1)" "$(cast balance "$DEMO_OPERATOR" --rpc-url "$F")" "$want"; then
  cast rpc anvil_setBalance "$DEMO_OPERATOR" "$(cast to-hex "$want")" --rpc-url "$F" >/dev/null
  cast rpc evm_mine --rpc-url "$F" >/dev/null # forge reads state at the latest mined block
  echo "fork only: operator balance raised to $(cast balance "$DEMO_OPERATOR" --ether --rpc-url "$F") ETH"
fi
forge script script/SepoliaDemo.s.sol --rpc-url "$F" --unlocked --sender "$DEMO_OPERATOR" --broadcast --slow | grep -E "Estimated total gas|SUCCESS|Error|written"
echo "== demo check";       forge script script/SepoliaDemo.s.sol --sig "check()" --rpc-url "$F" | grep -A4 "== Return =="

echo "== gas used (receipts)"
for f in Deploy.s.sol/11155111/commit-latest.json Deploy.s.sol/11155111/deployAndRegister-latest.json SepoliaDemo.s.sol/11155111/run-latest.json; do
  python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))["receipts"]; g=lambda x: int(x, 16)
gas=sum(g(x["gasUsed"]) for x in r); wei=sum(g(x["gasUsed"]) * g(x["effectiveGasPrice"]) for x in r)
print("%s: %d transactions, %d gas, %d wei" % (sys.argv[2], len(r), gas, wei))' "$FOUNDRY_BROADCAST/$f" "$f"
done
echo "deploymentBlock: $(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["deploymentBlock"])' "$DEPLOYMENT_FILE")"
