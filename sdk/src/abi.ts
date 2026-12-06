// ABIs of the Assay contracts, the PoolManager events the SDK reads, and ERC-20. Written from the sources:
// contracts/src/interfaces/IAssayRouter.sol, IAssayRegistry.sol, IBondVault.sol, contracts/src/meter/CurveMeter.sol
// (errors), and Uniswap v4-core at the pinned commit (IPoolManager.Initialize, IExtsload). A test compares every
// selector and topic with `forge inspect` output, so a contract change that is not reflected here fails the suite.
import { parseAbi } from "viem";

const poolKey = "struct PoolKey { address currency0; address currency1; uint24 fee; int24 tickSpacing; address hooks; }";
const guardedSwap =
  "struct GuardedSwap { PoolKey key; bool zeroForOne; int256 amountSpecified; uint160 sqrtPriceLimitX96; uint256 limitAmount; address recipient; uint256 deadline; bytes hookData; address reporter; }";
const evidence =
  "struct ViolationEvidence { bytes32 poolId; address hook; bool zeroForOne; int256 amountSpecified; uint160 sqrtPriceLimitX96; bytes32 hookDataHash; uint32 hallmarkVersion; uint24 maxLpFeePips; uint16 maxExtraBps; uint256 baselineAmount; int256 actualAmount; uint256 boundAmount; uint32 meterVersion; }";
const hallmark = "struct Hallmark { uint24 maxLpFeePips; uint16 maxExtraBps0to1; uint16 maxExtraBps1to0; uint32 version; }";
const hookRecord =
  "struct HookRecord { string label; address operator; bytes32 codeHash; uint8 status; uint8 strikes; uint64 suspendedAt; address recordsResolver; Hallmark active; Hallmark pending; uint64 eta; }";
const bond = "struct Bond { uint128 amount; uint64 unbondingAt; uint64 frozenAt; address reporter; }";

export const routerAbi = parseAbi([
  poolKey,
  guardedSwap,
  evidence,
  "function swap(GuardedSwap params) returns (uint8 outcome, uint256 amountIn, uint256 amountOut, uint256 inputRefund)",
  "function manager() view returns (address)",
  "function registry() view returns (address)",
  "function maxSteps() view returns (uint32)",
  "function maxCrossings() view returns (uint32)",
  "event GuardedSwapExecuted(bytes32 indexed poolId, address indexed hook, address indexed trader, uint256 amountIn, uint256 amountOut, uint256 inputRefund, uint256 baselineAmount)",
  "event ViolationDetected(bytes32 indexed poolId, address indexed hook, address indexed reporter, bytes32 evidenceHash, ViolationEvidence evidence)",
  "event ViolationRecordingFailed(address indexed hook, bytes32 evidenceHash)",
  "error DeadlineExpired()",
  "error ZeroAmount()",
  "error UnsupportedCurrency()",
  "error InvalidRecipient()",
  "error InvalidCaps()",
  "error HookNotGuardable(uint8 reason)",
  "error NonConforming(uint8 reason)",
  "error LimitNotMet(uint256 amount, uint256 limit)",
  "error NotPoolManager()",
  "error NotSelf()",
  "error AssayViolation(uint256 baselineAmount, int256 actualAmount, uint256 boundAmount)",
  "error MeasuredSwapFailed()",
  "error MeasuredPartialFill()",
]);

export const meterErrorsAbi = parseAbi([
  "error AmountSpecifiedZero()",
  "error InvalidLpFee(uint24 lpFee)",
  "error PoolNotInitialized()",
  "error PriceLimitAlreadyExceeded(uint160 sqrtPriceCurrentX96, uint160 sqrtPriceLimitX96)",
  "error PriceLimitOutOfBounds(uint160 sqrtPriceLimitX96)",
  "error InvalidFeeForExactOut()",
  "error StepLimitExceeded(uint32 maxSteps)",
  "error CrossingLimitExceeded(uint32 maxCrossings)",
]);

export const registryAbi = parseAbi([
  hallmark,
  hookRecord,
  "function guardView(address hook) view returns (uint8 status, Hallmark hallmark, bool codeMatches, bool bonded)",
  "function activeHallmark(address hook) view returns (Hallmark)",
  "function pendingHallmark(address hook) view returns (Hallmark hallmark, uint64 eta)",
  "function record(address hook) view returns (HookRecord)",
  "function router() view returns (address)",
  "function vault() view returns (address)",
  "function resolver() view returns (address)",
  "function initialized() view returns (bool)",
  "function parentLabel() view returns (string)",
  "function REINSTATE_DELAY() view returns (uint64)",
  "event HookRegistered(address indexed hook, string label, address indexed operator, bytes32 codeHash)",
  "event HookActivated(address indexed hook)",
  "event HallmarkActivated(address indexed hook, Hallmark hallmark)",
  "event HallmarkQueued(address indexed hook, Hallmark hallmark, uint64 eta)",
  "event ViolationRecorded(address indexed hook, address indexed reporter, bytes32 evidenceHash, uint8 strikes)",
  "event HookReinstated(address indexed hook)",
  "event HookRetired(address indexed hook)",
  "event HookRevoked(address indexed hook)",
  "error AlreadyInitialized()",
  "error NotDeployer()",
  "error NotInitialized()",
  "error InvalidAddress()",
  "error InvalidLabel()",
  "error LabelTaken()",
  "error HookAlreadyRegistered()",
  "error NotNamer()",
  "error NotOperator()",
  "error NotRouter()",
  "error InvalidHallmark()",
  "error InvalidStatus(uint8 status)",
  "error NotBonded()",
  "error ReinstateTooEarly(uint64 allowedAt)",
  "error NotParentRegistry()",
  "error UnsupportedHookPermissions(uint160 rejectedFlags)",
]);

export const vaultAbi = parseAbi([
  bond,
  "function settle(address hook)",
  "function isBonded(address hook) view returns (bool)",
  "function bondOf(address hook) view returns (Bond)",
  "function claimable(address account) view returns (uint256)",
  "function burned() view returns (uint256)",
  "function totalBonded() view returns (uint256)",
  "function totalClaimable() view returns (uint256)",
  "function registry() view returns (address)",
  "function UNBOND_DELAY() view returns (uint256)",
  "function BOUNTY_DELAY() view returns (uint256)",
  "event Bonded(address indexed hook, address indexed operator, uint256 amount, uint256 total)",
  "event UnbondStarted(address indexed hook, uint64 at)",
  "event UnbondCancelled(address indexed hook)",
  "event Withdrawn(address indexed hook, address indexed operator, uint256 amount)",
  "event Frozen(address indexed hook, address indexed reporter, uint256 amount)",
  "event Settled(address indexed hook, address indexed reporter, uint256 bounty, uint256 burned)",
  "event Claimed(address indexed account, address indexed to, uint256 amount)",
  "error InvalidAddress()",
  "error InvalidMinBond()",
  "error NotOperator()",
  "error NotRegistry()",
  "error ZeroAmount()",
  "error BelowMinBond(uint256 total, uint256 minBond)",
  "error BondFrozen()",
  "error NotFrozen()",
  "error AlreadyUnbonding()",
  "error NotUnbonding()",
  "error UnbondTooEarly(uint64 availableAt)",
  "error SettleTooEarly(uint64 availableAt)",
  "error NothingToWithdraw()",
  "error NothingToClaim()",
  "error TransferFailed()",
  "error Reentrancy()",
]);

export const poolManagerAbi = parseAbi([
  "event Initialize(bytes32 indexed id, address indexed currency0, address indexed currency1, uint24 fee, int24 tickSpacing, address hooks, uint160 sqrtPriceX96, int24 tick)",
  "function extsload(bytes32[] slots) view returns (bytes32[] values)",
]);

/** AssayResolver (contracts/src/registry/AssayResolver.sol): the canonical check for a DNS-encoded hook name. */
export const resolverAbi = parseAbi(["function canonicalHook(bytes name) view returns (address hook, uint8 status)"]);

export const erc20Abi = parseAbi([
  "function approve(address spender, uint256 amount) returns (bool)",
  "function allowance(address owner, address spender) view returns (uint256)",
  "function balanceOf(address account) view returns (uint256)",
  "function decimals() view returns (uint8)",
  "function symbol() view returns (string)",
]);
