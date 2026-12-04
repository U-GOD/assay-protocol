// SPDX-License-Identifier: MIT
// DISPOSABLE G3 SPIKE. Minimal ENSv2 IRegistry-compatible Assay subregistry (NOT production).
pragma solidity 0.8.26;

interface IRegistryLike {
    function getSubregistry(string calldata label) external view returns (address);
    function getResolver(string calldata label) external view returns (address);
    function getParent() external view returns (address parent, string memory label);
}

interface IOwnableLike { function owner() external view returns (address); }
interface IContractNamerLike { function isContractNamer(address) external view returns (bool); }

contract AssayRegistrySpike is IRegistryLike {
    enum Status { None, Active, Suspended, Revoked }

    struct Hallmark {
        uint24 maxLpFeePips;
        uint16 maxExtraBps0to1;
        uint16 maxExtraBps1to0;
        uint32 version;
    }

    struct HookRecord {
        string label;
        address operator;
        bytes32 codeHash;
        Status status;
        Hallmark active;
        Hallmark pending;
        uint64 eta; // 0 = no pending loosening
    }

    uint64 public constant TIMELOCK = 2 days;

    address public immutable parent; // ENSv2 .eth registry
    address public immutable deployer;
    string public parentLabel;
    address public resolver;
    address public reporter; // stands in for AssayRouter in this spike
    bool public nullResolverWhenSuspended; // VARIANT used only to demonstrate ancestor fallback

    mapping(bytes32 labelHash => address hook) public hookOfLabel;
    mapping(address hook => HookRecord) internal recs;

    error AlreadyInitialized();
    error LabelTaken();
    error HookAlreadyBound();
    error NotNamer();
    error NotOperator();
    error NotReporter();
    error BadLabel();
    error BadState();
    error InvalidHallmark();

    event HookRegistered(address indexed hook, string label, address operator, bytes32 codeHash);
    event HallmarkActivated(address indexed hook, uint32 version);
    event HallmarkQueued(address indexed hook, uint32 version, uint64 eta);
    event Suspended(address indexed hook, bytes32 evidenceHash);

    constructor(address parent_) {
        parent = parent_;
        deployer = msg.sender;
    }

    function initialize(string calldata parentLabel_, address resolver_, address reporter_, bool nullVariant) external {
        if (msg.sender != deployer || resolver != address(0)) revert AlreadyInitialized();
        parentLabel = parentLabel_;
        resolver = resolver_;
        reporter = reporter_;
        nullResolverWhenSuspended = nullVariant;
    }

    // ---------------- binding ----------------
    /// Same rule as ENSv2 AccountNamerLib.isNamer: account itself, Ownable owner, or IContractNamer approval.
    function isNamer(address account, address namer) public view returns (bool ok) {
        ok = account == namer;
        if (!ok && account.code.length > 0) {
            try IOwnableLike(account).owner() returns (address o) { ok = o == namer; } catch {}
            if (!ok) {
                try IContractNamerLike(account).isContractNamer(namer) returns (bool c) { ok = c; } catch {}
            }
        }
    }

    function register(string calldata label, address hook, Hallmark calldata h) external {
        _checkLabel(label);
        bytes32 lh = keccak256(bytes(label));
        if (hookOfLabel[lh] != address(0)) revert LabelTaken();
        if (recs[hook].status != Status.None) revert HookAlreadyBound();
        if (hook.code.length == 0 || !isNamer(hook, msg.sender)) revert NotNamer();
        if (h.maxLpFeePips > 1_000_000 || h.maxExtraBps0to1 > 10_000 || h.maxExtraBps1to0 > 10_000) revert InvalidHallmark();
        hookOfLabel[lh] = hook;
        HookRecord storage r = recs[hook];
        r.label = label;
        r.operator = msg.sender;
        r.codeHash = hook.codehash;
        r.status = Status.Active;
        r.active = Hallmark(h.maxLpFeePips, h.maxExtraBps0to1, h.maxExtraBps1to0, 1);
        emit HookRegistered(hook, label, msg.sender, r.codeHash);
    }

    // ---------------- hallmark lifecycle ----------------
    function proposeHallmark(address hook, Hallmark calldata h) external {
        HookRecord storage r = recs[hook];
        if (msg.sender != r.operator) revert NotOperator();
        if (r.status == Status.None || r.status == Status.Revoked) revert BadState();
        if (h.maxLpFeePips > 1_000_000 || h.maxExtraBps0to1 > 10_000 || h.maxExtraBps1to0 > 10_000) revert InvalidHallmark();
        _promote(r);
        uint32 v = (r.pending.version > r.active.version ? r.pending.version : r.active.version) + 1;
        Hallmark memory nh = Hallmark(h.maxLpFeePips, h.maxExtraBps0to1, h.maxExtraBps1to0, v);
        bool tighter = h.maxLpFeePips <= r.active.maxLpFeePips && h.maxExtraBps0to1 <= r.active.maxExtraBps0to1
            && h.maxExtraBps1to0 <= r.active.maxExtraBps1to0;
        if (tighter) {
            r.active = nh;
            delete r.pending;
            r.eta = 0;
            emit HallmarkActivated(hook, v);
        } else {
            r.pending = nh;
            r.eta = uint64(block.timestamp) + TIMELOCK;
            emit HallmarkQueued(hook, v, r.eta);
        }
    }

    function _promote(HookRecord storage r) internal {
        if (r.eta != 0 && block.timestamp >= r.eta) {
            r.active = r.pending;
            delete r.pending;
            r.eta = 0;
        }
    }

    /// Effective hallmark at this block (lazy promotion, deterministic).
    function activeHallmark(address hook) public view returns (Hallmark memory h) {
        HookRecord storage r = recs[hook];
        h = (r.eta != 0 && block.timestamp >= r.eta) ? r.pending : r.active;
    }

    function pendingHallmark(address hook) external view returns (Hallmark memory h, uint64 eta) {
        HookRecord storage r = recs[hook];
        if (r.eta != 0 && block.timestamp < r.eta) return (r.pending, r.eta);
    }

    // ---------------- status ----------------
    function suspend(address hook, bytes32 evidenceHash) external {
        if (msg.sender != reporter) revert NotReporter();
        HookRecord storage r = recs[hook];
        if (r.status != Status.Active) revert BadState();
        r.status = Status.Suspended;
        emit Suspended(hook, evidenceHash);
    }

    /// Router critical path: a single direct read, keyed by hook address.
    function guardView(address hook)
        external view returns (Status status, Hallmark memory h, bytes32 pinnedCodeHash, bool codeMatches)
    {
        HookRecord storage r = recs[hook];
        status = r.status;
        h = activeHallmark(hook);
        pinnedCodeHash = r.codeHash;
        codeMatches = r.status != Status.None && hook.codehash == r.codeHash;
    }

    function record(address hook) external view returns (string memory label, address operator, Status status) {
        HookRecord storage r = recs[hook];
        return (r.label, r.operator, r.status);
    }

    // ---------------- ENSv2 IRegistry ----------------
    function getSubregistry(string calldata) external pure returns (address) {
        return address(0); // hook names are leaves
    }

    function getResolver(string calldata label) external view returns (address) {
        address hook = hookOfLabel[keccak256(bytes(label))];
        if (hook == address(0)) return address(0);
        if (nullResolverWhenSuspended && recs[hook].status == Status.Suspended) return address(0);
        return resolver;
    }

    function getParent() external view returns (address, string memory) {
        return (parent, parentLabel);
    }

    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id == 0x01ffc9a7 || id == type(IRegistryLike).interfaceId;
    }

    /// The parent .eth token (ERC1155) is minted to this contract, so it must accept it.
    function onERC1155Received(address, address, uint256, uint256, bytes calldata) external pure returns (bytes4) {
        return this.onERC1155Received.selector;
    }

    function _checkLabel(string calldata label) internal pure {
        bytes memory b = bytes(label);
        if (b.length == 0 || b.length > 63) revert BadLabel();
        for (uint256 i; i < b.length; i++) {
            bytes1 c = b[i];
            if (!((c >= 0x61 && c <= 0x7a) || (c >= 0x30 && c <= 0x39) || c == 0x2d)) revert BadLabel();
        }
    }
}
