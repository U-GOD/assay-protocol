// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title IAssayRegistry
/// @notice Hook binding, hallmarks, status and the ENSv2 subregistry for hook names.
/// @dev Specification: docs/IMPLEMENTATION_PLAN.md section 5.2. Decisions D-006, D-007, D-010, D-016.
interface IAssayRegistry {
    enum Status {
        None,
        Registered,
        Active,
        Suspended,
        Revoked
    }

    /// @notice A hook's declared bound. `version` is assigned by the registry.
    struct Hallmark {
        uint24 maxLpFeePips; // <= 1_000_000
        uint16 maxExtraBps0to1; // <= 10_000
        uint16 maxExtraBps1to0; // <= 10_000
        uint32 version;
    }

    struct HookRecord {
        string label;
        address operator;
        bytes32 codeHash;
        Status status;
        uint8 strikes;
        uint64 suspendedAt;
        address recordsResolver;
        Hallmark active;
        Hallmark pending;
        uint64 eta; // 0 when no loosening is pending
    }

    error AlreadyInitialized();
    error NotDeployer();
    error NotInitialized();
    error InvalidAddress();
    error InvalidLabel();
    error LabelTaken();
    error HookAlreadyRegistered();
    error NotNamer();
    error NotOperator();
    error NotRouter();
    error InvalidHallmark();
    error InvalidStatus(Status status);
    error NotBonded();
    error ReinstateTooEarly(uint64 allowedAt);
    error NotParentRegistry();
    /// @notice The hook address carries a Uniswap v4 permission that v1 assurance does not support (D-023): bit 3
    ///         (beforeSwapReturnDelta, custom curves), bit 1 or bit 0 (liquidity return deltas). `rejectedFlags` holds
    ///         the offending bits.
    error UnsupportedHookPermissions(uint160 rejectedFlags);

    event Initialized(string parentLabel, address resolver, address router, address vault);
    event HookRegistered(address indexed hook, string label, address indexed operator, bytes32 codeHash);
    event HookActivated(address indexed hook);
    event HallmarkActivated(address indexed hook, Hallmark hallmark);
    event HallmarkQueued(address indexed hook, Hallmark hallmark, uint64 eta);
    event RecordsResolverSet(address indexed hook, address recordsResolver);
    event ViolationRecorded(address indexed hook, address indexed reporter, bytes32 evidenceHash, uint8 strikes);
    event HookReinstated(address indexed hook);
    event HookRetired(address indexed hook);
    event HookRevoked(address indexed hook);

    // Operator-facing
    /// @dev Reverts `UnsupportedHookPermissions` for a hook address with any bit in the registry's rejected set (D-023).
    function register(string calldata label, address hook, Hallmark calldata hallmark, address recordsResolver)
        external;
    function activate(address hook) external;
    function proposeHallmark(address hook, Hallmark calldata hallmark) external;
    function setRecordsResolver(address hook, address recordsResolver) external;
    function reinstate(address hook) external;
    function retire(address hook) external;

    // Protocol
    function recordViolation(address hook, address reporter, bytes32 evidenceHash) external;

    // Views
    function guardView(address hook)
        external
        view
        returns (Status status, Hallmark memory hallmark, bool codeMatches, bool bonded);
    function activeHallmark(address hook) external view returns (Hallmark memory);
    function pendingHallmark(address hook) external view returns (Hallmark memory hallmark, uint64 eta);
    function record(address hook) external view returns (HookRecord memory);
    function statusOf(address hook) external view returns (Status);
    function operatorOf(address hook) external view returns (address);
    function hookOfLabel(bytes32 labelHash) external view returns (address);
    function isNamer(address account, address namer) external view returns (bool);
}
