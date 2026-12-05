// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IAssayRegistry} from "../interfaces/IAssayRegistry.sol";
import {IBondVault} from "../interfaces/IBondVault.sol";
import {IENSv2Registry} from "../interfaces/IENSv2Registry.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";

/// @dev Interfaces used by the ENSv2 namer rule (AccountNamerLib at contracts-v2 0f10caf).
interface IOwnableOwner {
    function owner() external view returns (address);
}

interface IContractNamer {
    function isContractNamer(address namer) external view returns (bool);
}

/// @title AssayRegistry
/// @notice Binds Uniswap v4 hooks to labels under the Assay parent `.eth` name, stores each hook's operator, pinned
///         code hash, hallmark (with a timelock on loosening) and status, and acts as the ENSv2 subregistry for hook
///         names so that the Universal Resolver reaches `AssayResolver` for every bound label.
/// @dev Specification: docs/IMPLEMENTATION_PLAN.md sections 3.1, 3.2, 3.6 and 5.2.
///      Decisions: D-006 (minimal IRegistry, hook names are leaves), D-007 (explicit status, never a null resolver),
///      D-009 (the parent token is held here), D-010 (namer binding, fixed operator, code hash pin), D-016 (hallmarks).
///      D-023 (v1 hook scope: no custom-curve or liquidity return-delta permissions).
///      Invariants: I-6, I-7, I-8, I-11, I-12, I-14, I-17.
///      There is no administrator. The deployer can only call `initialize`, once.
contract AssayRegistry is IAssayRegistry, IENSv2Registry {
    uint64 public constant HALLMARK_TIMELOCK = 2 days;
    uint64 public constant REINSTATE_DELAY = 2 days;
    uint8 public constant MAX_STRIKES = 3;
    uint24 internal constant MAX_LP_FEE = 1_000_000;
    uint16 internal constant MAX_BPS = 10_000;

    /// @notice Uniswap v4 permission bits a registrable hook address must not carry (D-023, M2.6 finding N-01).
    ///         beforeSwapReturnDelta lets a hook price the swap itself instead of the pool, so the hook-free baseline
    ///         would be controlled by whoever adds liquidity; the liquidity return deltas are custom accounting that
    ///         v1 assurance does not need. The PoolManager reads permissions only from these address bits.
    uint160 public constant REJECTED_HOOK_FLAGS = Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG
        | Hooks.AFTER_ADD_LIQUIDITY_RETURNS_DELTA_FLAG | Hooks.AFTER_REMOVE_LIQUIDITY_RETURNS_DELTA_FLAG;

    /// @notice The ENSv2 `.eth` registry that holds the parent name.
    address public immutable ethRegistry;
    address public immutable deployer;

    string public parentLabel;
    address public resolver;
    address public router;
    IBondVault public vault;
    bool public initialized;

    /// @inheritdoc IAssayRegistry
    mapping(bytes32 labelHash => address hook) public hookOfLabel;
    mapping(address hook => HookRecord) internal _records;

    modifier onlyOperator(address hook) {
        // Unregistered hooks have a zero operator, which can never be msg.sender.
        if (msg.sender != _records[hook].operator) revert NotOperator();
        _;
    }

    constructor(address ethRegistry_) {
        if (ethRegistry_ == address(0)) revert InvalidAddress();
        ethRegistry = ethRegistry_;
        deployer = msg.sender;
    }

    /// @notice One-time wiring. Nothing set here can be changed afterwards (I-14).
    function initialize(string calldata parentLabel_, address resolver_, address router_, address vault_) external {
        if (msg.sender != deployer) revert NotDeployer();
        if (initialized) revert AlreadyInitialized();
        if (resolver_ == address(0) || router_ == address(0) || vault_ == address(0)) revert InvalidAddress();
        _checkLabel(parentLabel_);
        initialized = true;
        parentLabel = parentLabel_;
        resolver = resolver_;
        router = router_;
        vault = IBondVault(vault_);
        emit Initialized(parentLabel_, resolver_, router_, vault_);
    }

    // ------------------------------------------------------------------
    // Operator-facing
    // ------------------------------------------------------------------

    /// @inheritdoc IAssayRegistry
    /// @dev The caller must be a namer of `hook` under the ENSv2 rule: the hook itself, its `owner()`, or an address
    ///      the hook approves through `isContractNamer`. The caller becomes the operator permanently (D-010).
    function register(string calldata label, address hook, Hallmark calldata hallmark, address recordsResolver)
        external
    {
        if (!initialized) revert NotInitialized();
        uint160 rejected = uint160(hook) & REJECTED_HOOK_FLAGS;
        if (rejected != 0) revert UnsupportedHookPermissions(rejected);
        _checkLabel(label);
        bytes32 labelHash = keccak256(bytes(label));
        if (hookOfLabel[labelHash] != address(0)) revert LabelTaken();
        if (_records[hook].status != Status.None) revert HookAlreadyRegistered();
        if (hook.code.length == 0 || !isNamer(hook, msg.sender)) revert NotNamer();
        _checkHallmark(hallmark);
        _checkRecordsResolver(recordsResolver);

        hookOfLabel[labelHash] = hook;
        HookRecord storage r = _records[hook];
        r.label = label;
        r.operator = msg.sender;
        r.codeHash = hook.codehash;
        r.status = Status.Registered;
        r.recordsResolver = recordsResolver;
        r.active = Hallmark(hallmark.maxLpFeePips, hallmark.maxExtraBps0to1, hallmark.maxExtraBps1to0, 1);

        emit HookRegistered(hook, label, msg.sender, r.codeHash);
        emit HallmarkActivated(hook, r.active);
        if (recordsResolver != address(0)) emit RecordsResolverSet(hook, recordsResolver);
    }

    /// @inheritdoc IAssayRegistry
    function activate(address hook) external onlyOperator(hook) {
        HookRecord storage r = _records[hook];
        if (r.status != Status.Registered) revert InvalidStatus(r.status);
        if (!vault.isBonded(hook)) revert NotBonded();
        r.status = Status.Active;
        emit HookActivated(hook);
    }

    /// @inheritdoc IAssayRegistry
    /// @dev D-016: a hallmark at most as loose as the effective one in every field applies immediately and cancels
    ///      any pending loosening. Anything else is a loosening: it becomes pending, replacing any earlier pending
    ///      hallmark, and takes effect HALLMARK_TIMELOCK after this call, without a further transaction.
    function proposeHallmark(address hook, Hallmark calldata hallmark) external onlyOperator(hook) {
        HookRecord storage r = _records[hook];
        Status s = r.status;
        if (s != Status.Registered && s != Status.Active && s != Status.Suspended) revert InvalidStatus(s);
        _checkHallmark(hallmark);
        _promote(r);

        uint32 version = (r.pending.version > r.active.version ? r.pending.version : r.active.version) + 1;
        Hallmark memory next =
            Hallmark(hallmark.maxLpFeePips, hallmark.maxExtraBps0to1, hallmark.maxExtraBps1to0, version);

        if (_isTightening(next, r.active)) {
            r.active = next;
            delete r.pending;
            r.eta = 0;
            emit HallmarkActivated(hook, next);
        } else {
            uint64 eta = uint64(block.timestamp) + HALLMARK_TIMELOCK;
            r.pending = next;
            r.eta = eta;
            emit HallmarkQueued(hook, next, eta);
        }
    }

    /// @inheritdoc IAssayRegistry
    function setRecordsResolver(address hook, address recordsResolver) external onlyOperator(hook) {
        _checkRecordsResolver(recordsResolver);
        _records[hook].recordsResolver = recordsResolver;
        emit RecordsResolverSet(hook, recordsResolver);
    }

    /// @inheritdoc IAssayRegistry
    /// @dev Returns the hook to Registered; the operator must hold a fresh bond and call `activate` again.
    function reinstate(address hook) external onlyOperator(hook) {
        HookRecord storage r = _records[hook];
        if (r.status != Status.Suspended) revert InvalidStatus(r.status);
        uint64 allowedAt = r.suspendedAt + REINSTATE_DELAY;
        if (block.timestamp < allowedAt) revert ReinstateTooEarly(allowedAt);
        r.status = Status.Registered;
        emit HookReinstated(hook);
    }

    /// @inheritdoc IAssayRegistry
    /// @dev Revoked is terminal. The label stays bound to this hook forever, so it can never name another hook.
    function retire(address hook) external onlyOperator(hook) {
        HookRecord storage r = _records[hook];
        if (r.status != Status.Registered && r.status != Status.Active) revert InvalidStatus(r.status);
        r.status = Status.Revoked;
        emit HookRetired(hook);
    }

    // ------------------------------------------------------------------
    // Protocol
    // ------------------------------------------------------------------

    /// @inheritdoc IAssayRegistry
    /// @dev Router only (I-6). The router calls this only for clean, complete measurements (D-011).
    function recordViolation(address hook, address reporter, bytes32 evidenceHash) external {
        if (msg.sender != router) revert NotRouter();
        HookRecord storage r = _records[hook];
        if (r.status != Status.Active) revert InvalidStatus(r.status);

        uint8 strikes = r.strikes + 1;
        r.strikes = strikes;
        r.suspendedAt = uint64(block.timestamp);
        r.status = strikes >= MAX_STRIKES ? Status.Revoked : Status.Suspended;

        emit ViolationRecorded(hook, reporter, evidenceHash, strikes);
        if (strikes >= MAX_STRIKES) emit HookRevoked(hook);

        vault.onViolation(hook, reporter);
    }

    // ------------------------------------------------------------------
    // Views
    // ------------------------------------------------------------------

    /// @inheritdoc IAssayRegistry
    /// @dev The router's single read before a guarded swap (D-008). `bonded` is only queried for registered hooks.
    function guardView(address hook)
        external
        view
        returns (Status status, Hallmark memory hallmark, bool codeMatches, bool bonded)
    {
        HookRecord storage r = _records[hook];
        status = r.status;
        if (status == Status.None) return (status, hallmark, false, false);
        hallmark = _effective(r);
        codeMatches = hook.codehash == r.codeHash;
        bonded = vault.isBonded(hook);
    }

    /// @inheritdoc IAssayRegistry
    function activeHallmark(address hook) external view returns (Hallmark memory) {
        return _effective(_records[hook]);
    }

    /// @inheritdoc IAssayRegistry
    function pendingHallmark(address hook) external view returns (Hallmark memory hallmark, uint64 eta) {
        HookRecord storage r = _records[hook];
        if (r.eta != 0 && block.timestamp < r.eta) return (r.pending, r.eta);
    }

    /// @inheritdoc IAssayRegistry
    /// @dev Returns the stored record. `active`/`pending` are as stored; use `activeHallmark` and `pendingHallmark`
    ///      for values with lazy promotion applied.
    function record(address hook) external view returns (HookRecord memory) {
        return _records[hook];
    }

    /// @inheritdoc IAssayRegistry
    function statusOf(address hook) external view returns (Status) {
        return _records[hook].status;
    }

    /// @inheritdoc IAssayRegistry
    function operatorOf(address hook) external view returns (address) {
        return _records[hook].operator;
    }

    /// @inheritdoc IAssayRegistry
    function isNamer(address account, address namer) public view returns (bool canName) {
        canName = account == namer;
        if (!canName && account.code.length > 0) {
            try IOwnableOwner(account).owner() returns (address owner) {
                canName = owner == namer;
            } catch {}
            if (!canName) {
                try IContractNamer(account).isContractNamer(namer) returns (bool can) {
                    canName = can;
                } catch {}
            }
        }
    }

    // ------------------------------------------------------------------
    // ENSv2 registry
    // ------------------------------------------------------------------

    /// @inheritdoc IENSv2Registry
    /// @dev Hook names are leaves (D-006).
    function getSubregistry(string calldata) external pure returns (address) {
        return address(0);
    }

    /// @inheritdoc IENSv2Registry
    /// @dev Every bound label resolves to AssayResolver in every status (D-007, I-12). Returning zero for a bound
    ///      label would make the Universal Resolver fall back to the parent's resolver (observed in G3).
    function getResolver(string calldata label) external view returns (address) {
        if (hookOfLabel[keccak256(bytes(label))] == address(0)) return address(0);
        return resolver;
    }

    /// @inheritdoc IENSv2Registry
    function getParent() external view returns (address parent, string memory label) {
        return (ethRegistry, parentLabel);
    }

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == 0x01ffc9a7 // ERC-165
            || interfaceId == type(IENSv2Registry).interfaceId || interfaceId == 0x4e2312e0; // ERC-1155 receiver
    }

    /// @notice Accepts the parent name token, and only from the `.eth` registry (D-009).
    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external view returns (bytes4) {
        if (msg.sender != ethRegistry) revert NotParentRegistry();
        return this.onERC1155Received.selector;
    }

    function onERC1155BatchReceived(address, address, uint256[] calldata, uint256[] calldata, bytes calldata)
        external
        view
        returns (bytes4)
    {
        if (msg.sender != ethRegistry) revert NotParentRegistry();
        return this.onERC1155BatchReceived.selector;
    }

    // ------------------------------------------------------------------
    // Internal
    // ------------------------------------------------------------------

    function _effective(HookRecord storage r) internal view returns (Hallmark memory) {
        return (r.eta != 0 && block.timestamp >= r.eta) ? r.pending : r.active;
    }

    function _promote(HookRecord storage r) internal {
        if (r.eta != 0 && block.timestamp >= r.eta) {
            r.active = r.pending;
            delete r.pending;
            r.eta = 0;
        }
    }

    function _isTightening(Hallmark memory next, Hallmark memory current) internal pure returns (bool) {
        return next.maxLpFeePips <= current.maxLpFeePips && next.maxExtraBps0to1 <= current.maxExtraBps0to1
            && next.maxExtraBps1to0 <= current.maxExtraBps1to0;
    }

    function _checkHallmark(Hallmark calldata h) internal pure {
        if (h.maxLpFeePips > MAX_LP_FEE || h.maxExtraBps0to1 > MAX_BPS || h.maxExtraBps1to0 > MAX_BPS) {
            revert InvalidHallmark();
        }
    }

    /// @dev Forwarding to AssayResolver or to this registry would recurse.
    function _checkRecordsResolver(address r) internal view {
        if (r == address(this) || (r != address(0) && r == resolver)) revert InvalidAddress();
    }

    /// @dev 1 to 63 bytes of [a-z0-9-], not starting or ending with '-'.
    function _checkLabel(string calldata label) internal pure {
        bytes calldata b = bytes(label);
        uint256 n = b.length;
        if (n == 0 || n > 63 || b[0] == 0x2d || b[n - 1] == 0x2d) revert InvalidLabel();
        for (uint256 i; i < n; ++i) {
            bytes1 c = b[i];
            if (!((c >= 0x61 && c <= 0x7a) || (c >= 0x30 && c <= 0x39) || c == 0x2d)) revert InvalidLabel();
        }
    }
}
