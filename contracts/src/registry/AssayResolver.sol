// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IAssayRegistry} from "../interfaces/IAssayRegistry.sol";
import {IBondVault} from "../interfaces/IBondVault.sol";
import {IENSv2Registry} from "../interfaces/IENSv2Registry.sol";
import {AssayRegistry} from "./AssayRegistry.sol";

/// @dev Token views of the live ENSv2 `.eth` PermissionedRegistry (contracts-v2 0f10caf), used only by the canonical
///      check. Verified on a Sepolia fork (test/fork/AssayEns.fork.t.sol).
interface IENSv2TokenRegistry {
    function getTokenId(uint256 anyId) external view returns (uint256);
    function ownerOf(uint256 tokenId) external view returns (address);
    function isOnlyAssignee(uint256 anyId, uint256 roleBitmap, address account) external view returns (bool);
}

/// @dev The review resolver's record lookup (PermissionedResolver, contracts-v2 0f10caf): 0 means the node has no
///      record of its own and reads would fall back to the default record.
interface IReviewRecordIds {
    function getRecordId(bytes32 node) external view returns (uint256);
}

/// @title AssayResolver
/// @notice ENSIP-10 extended resolver for the Assay parent name and every hook name `<label>.<parent>.eth`. Every
///         Assay record is computed from `AssayRegistry` and `BondVault` state at the moment it is read, so no record
///         can be stale and no address can write one (D-006, D-007, D-024).
/// @dev Specification: docs/IMPLEMENTATION_PLAN.md section 5.5. Invariants I-12, I-13, I-18.
///      There is no owner and no setter. The registry, the ENS root and the review resolver are fixed at construction
///      (I-14).
///      Calls to operator-chosen contracts (`recordsResolver`) and to the review resolver are static, gas-capped,
///      bounded in return size and validated; any failure yields an empty value.
contract AssayResolver {
    using Strings for uint256;
    using Strings for address;

    /// @notice Gas forwarded to a records resolver or the review resolver per call. Enough to read a record that fills
    ///         `MAX_FORWARD_RETURN` from storage (independent review IR-03).
    uint256 public constant FORWARD_GAS = 300_000;
    /// @notice Largest return payload accepted from a forwarded call, in bytes.
    uint256 public constant MAX_FORWARD_RETURN = 4096;

    bytes4 internal constant ADDR = 0x3b3b57de; // addr(bytes32)
    bytes4 internal constant ADDR_COIN = 0xf1cb7e06; // addr(bytes32,uint256)
    bytes4 internal constant TEXT = 0x59d1d43c; // text(bytes32,string)
    bytes4 internal constant DATA = 0xecbfada3; // data(bytes32,string), ENSIP-24
    bytes4 internal constant RESOLVE = 0x9061b923; // resolve(bytes,bytes), ENSIP-10
    uint256 internal constant COIN_TYPE_ETH = 60;
    /// @dev `RegistryRolesLib` (contracts-v2 0f10caf): ROLE_SET_SUBREGISTRY, ROLE_SET_RESOLVER and their admin roles.
    ///      Whoever holds one of these on the parent token can re-route the namespace.
    uint256 internal constant PARENT_ROUTING_ROLES = (1 << 20) | ((1 << 20) << 128) | (1 << 24) | ((1 << 24) << 128);

    /// @notice The registry whose state every record is computed from.
    AssayRegistry public immutable registry;
    /// @notice The ENSv2 root registry used by the live Universal Resolver (docs/DEPLOYMENTS.md). `canonicalHook`
    ///         checks that it still routes `eth` to the registry's `.eth` registry.
    IENSv2Registry public immutable rootRegistry;
    /// @notice Shared review resolver (a PermissionedResolver proxy, section 5.6) serving `assay.review.<id>`. Zero
    ///         disables reviewer records.
    address public immutable reviewResolver;

    /// @notice The node in `data` is not the namehash of `name` (I-13).
    error NodeMismatch();
    /// @notice `name` is not a well-formed DNS-encoded name.
    error InvalidName();
    /// @notice `data` is shorter than a selector and a node.
    error InvalidData();
    /// @notice The record type is not served (fail closed).
    error UnsupportedSelector(bytes4 selector);

    constructor(AssayRegistry registry_, IENSv2Registry rootRegistry_, address reviewResolver_) {
        if (address(registry_) == address(0) || address(rootRegistry_) == address(0)) {
            revert IAssayRegistry.InvalidAddress();
        }
        registry = registry_;
        rootRegistry = rootRegistry_;
        reviewResolver = reviewResolver_;
    }

    /// @notice ERC-165.
    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id == 0x01ffc9a7 || id == RESOLVE || id == ADDR || id == ADDR_COIN || id == TEXT || id == DATA;
    }

    /// @notice ENSIP-10 entry point, called by the Universal Resolver for the parent name, every hook name, and any
    ///         descendant that falls back to this resolver. Anyone may call it.
    /// @param name DNS-encoded name.
    /// @param data ABI-encoded record call whose first argument is the node of `name`.
    /// @return The ABI-encoded record value. Names that are not exactly a bound hook name get empty values.
    /// @dev Reverts `InvalidName`, `InvalidData`, `NodeMismatch` or `UnsupportedSelector`.
    function resolve(bytes calldata name, bytes calldata data) external view returns (bytes memory) {
        if (data.length < 36) revert InvalidData();
        if (bytes32(data[4:36]) != _namehash(name)) revert NodeMismatch();
        bytes4 selector = bytes4(data[:4]);

        (address hook, bool isParent) = _match(name);

        if (selector == ADDR) return abi.encode(hook);
        if (selector == ADDR_COIN) {
            if (data.length < 68) revert InvalidData();
            uint256 coinType = uint256(bytes32(data[36:68]));
            bytes memory a = coinType == COIN_TYPE_ETH && hook != address(0) ? abi.encodePacked(hook) : bytes("");
            return abi.encode(a);
        }
        if (selector == TEXT) {
            (, string memory key) = abi.decode(data[4:], (bytes32, string));
            if (isParent) {
                return abi.encode(keccak256(bytes(key)) == keccak256("description") ? "Assay hook namespace" : "");
            }
            if (hook == address(0)) return abi.encode("");
            return _text(hook, name, data, key);
        }
        if (selector == DATA) {
            (, string memory key) = abi.decode(data[4:], (bytes32, string));
            bytes memory v;
            if (
                hook != address(0) && keccak256(bytes(key)) == keccak256("assay.hallmark")
                    && registry.statusOf(hook) == IAssayRegistry.Status.Active
            ) v = abi.encode(registry.activeHallmark(hook));
            return abi.encode(v);
        }
        revert UnsupportedSelector(selector);
    }

    /// @notice On-chain canonical check (D-024, D-025): the hook bound to `name`, only if `name` is exactly
    ///         `<label>.<parent>.eth`, the label is bound in the registry, the registry names this resolver, the root
    ///         registry still routes `eth` to the registry's `.eth` registry, that registry routes the parent label to
    ///         this registry and this resolver, and the registry still owns the parent token. Returns zero and
    ///         `Status.None` otherwise, including when the parent name has expired, is owned by anyone else (even if
    ///         routed to Assay), or a call to an ENS registry reverts.
    /// @dev Reverts `InvalidName` for a malformed name. Anyone may call it.
    function canonicalHook(bytes calldata name) external view returns (address hook, IAssayRegistry.Status status) {
        _namehash(name); // validates the encoding
        (address h, bool isParent) = _match(name);
        if (h == address(0) || isParent) return (address(0), IAssayRegistry.Status.None);
        if (registry.resolver() != address(this) || !_controlsParent()) {
            return (address(0), IAssayRegistry.Status.None);
        }
        return (h, registry.statusOf(h));
    }

    /// @dev True only while the live ENS tree routes `<parent>.eth` to this registry and resolver, the registry owns
    ///      the parent token, and the registry is the only holder of the roles that can re-route it (review findings
    ///      R-01, R-02, IR-05). Any revert or malformed answer from an ENS registry counts as false (IR-04).
    function _controlsParent() internal view returns (bool) {
        address eth = registry.ethRegistry();
        string memory parent = registry.parentLabel();
        uint256 reg = uint256(uint160(address(registry)));
        (bool ok, uint256 w) = _ensRead(address(rootRegistry), abi.encodeCall(IENSv2Registry.getSubregistry, ("eth")));
        if (!ok || w != uint256(uint160(eth))) return false;
        (ok, w) = _ensRead(eth, abi.encodeCall(IENSv2Registry.getSubregistry, (parent)));
        if (!ok || w != reg) return false;
        (ok, w) = _ensRead(eth, abi.encodeCall(IENSv2Registry.getResolver, (parent)));
        if (!ok || w != uint256(uint160(address(this)))) return false;
        (ok, w) = _ensRead(eth, abi.encodeCall(IENSv2TokenRegistry.getTokenId, (uint256(keccak256(bytes(parent))))));
        if (!ok) return false;
        uint256 tokenId = w;
        (ok, w) = _ensRead(eth, abi.encodeCall(IENSv2TokenRegistry.ownerOf, (tokenId)));
        if (!ok || w != reg) return false;
        (ok, w) = _ensRead(
            eth, abi.encodeCall(IENSv2TokenRegistry.isOnlyAssignee, (tokenId, PARENT_ROUTING_ROLES, address(registry)))
        );
        return ok && w == 1;
    }

    /// @dev Static call returning one word. False on revert or on a return shorter than a word, so a malformed answer
    ///      cannot make the canonical check revert.
    function _ensRead(address target, bytes memory payload) internal view returns (bool ok, uint256 word) {
        bytes memory ret;
        (ok, ret) = target.staticcall(payload);
        if (!ok || ret.length < 32) return (false, 0);
        word = abi.decode(ret, (uint256));
    }

    // ------------------------------------------------------------------
    // Records
    // ------------------------------------------------------------------

    function _text(address hook, bytes calldata name, bytes calldata data, string memory key)
        internal
        view
        returns (bytes memory)
    {
        bytes memory k = bytes(key);
        if (!_hasAssayPrefix(k)) return abi.encode(_forwardRecords(hook, name, data));
        if (_isReviewKey(k)) return abi.encode(_forwardReview(name, data));

        IAssayRegistry.HookRecord memory r = registry.record(hook);
        bytes32 kh = keccak256(k);
        string memory v;
        if (kh == keccak256("assay.status")) {
            v = _statusText(r.status);
        } else if (kh == keccak256("assay.hallmark")) {
            if (r.status == IAssayRegistry.Status.Active) v = _hallmarkText(registry.activeHallmark(hook));
        } else if (kh == keccak256("assay.pending")) {
            if (r.status == IAssayRegistry.Status.Active) {
                (IAssayRegistry.Hallmark memory p, uint64 eta) = registry.pendingHallmark(hook);
                if (eta != 0) v = string.concat(_hallmarkText(p), ";eta=", uint256(eta).toString());
            }
        } else if (kh == keccak256("assay.hook")) {
            v = hook.toHexString();
        } else if (kh == keccak256("assay.operator")) {
            v = r.operator.toHexString();
        } else if (kh == keccak256("assay.codehash")) {
            v = uint256(r.codeHash).toHexString(32);
        } else if (kh == keccak256("assay.strikes")) {
            v = uint256(r.strikes).toString();
        } else if (kh == keccak256("assay.bond")) {
            IBondVault vault = registry.vault();
            v = (vault.isBonded(hook) ? uint256(vault.bondOf(hook).amount) : 0).toString();
        } else if (kh == keccak256("assay.guardable")) {
            (IAssayRegistry.Status s,, bool codeMatches, bool bonded) = registry.guardView(hook);
            v = s == IAssayRegistry.Status.Active && codeMatches && bonded ? "true" : "false";
        } else if (kh == keccak256("assay.revocation")) {
            if (r.status == IAssayRegistry.Status.Revoked) {
                v = r.strikes >= registry.MAX_STRIKES() ? "violations" : "retired";
            }
        }
        // Any other `assay.` key: empty, never forwarded.
        return abi.encode(v);
    }

    function _statusText(IAssayRegistry.Status s) internal pure returns (string memory) {
        if (s == IAssayRegistry.Status.Registered) return "registered";
        if (s == IAssayRegistry.Status.Active) return "active";
        if (s == IAssayRegistry.Status.Suspended) return "suspended";
        if (s == IAssayRegistry.Status.Revoked) return "revoked";
        return "";
    }

    function _hallmarkText(IAssayRegistry.Hallmark memory h) internal pure returns (string memory) {
        return string.concat(
            "v",
            uint256(h.version).toString(),
            ";maxLpFeePips=",
            uint256(h.maxLpFeePips).toString(),
            ";maxExtraBps0to1=",
            uint256(h.maxExtraBps0to1).toString(),
            ";maxExtraBps1to0=",
            uint256(h.maxExtraBps1to0).toString()
        );
    }

    // ------------------------------------------------------------------
    // Forwarding
    // ------------------------------------------------------------------

    /// @dev Operator records (agent records and any non-`assay.` text key). Tries ENSIP-10 `resolve` first, then the
    ///      plain `text` call, against the hook's records resolver. Unset, failing or malformed answers are empty.
    function _forwardRecords(address hook, bytes calldata name, bytes calldata data)
        internal
        view
        returns (string memory)
    {
        address target = registry.record(hook).recordsResolver;
        if (target == address(0)) return "";
        (bool ok, string memory v) = _forwardResolve(target, name, data);
        if (ok) return v;
        (ok, v) = _call(target, data);
        return ok ? v : "";
    }

    /// @dev `assay.review.<id>` keys, from the review resolver only, and only if the name has a record of its own
    ///      there: the default record (written on the root name) would otherwise apply to every hook (IR-02).
    function _forwardReview(bytes calldata name, bytes calldata data) internal view returns (string memory) {
        if (reviewResolver == address(0)) return "";
        (bool ok, bytes memory ret) =
            _staticcall(reviewResolver, abi.encodeCall(IReviewRecordIds.getRecordId, (bytes32(data[4:36]))));
        if (!ok || ret.length != 32 || abi.decode(ret, (uint256)) == 0) return "";
        string memory v;
        (ok, v) = _forwardResolve(reviewResolver, name, data);
        return ok ? v : "";
    }

    /// @dev `resolve(name, data)` returns `abi.encode(bytes)` whose content must itself be an ABI-encoded string.
    function _forwardResolve(address target, bytes calldata name, bytes calldata data)
        internal
        view
        returns (bool, string memory)
    {
        (bool ok, bytes memory ret) = _staticcall(target, abi.encodeWithSelector(RESOLVE, name, data));
        if (!ok || !_isAbiBytes(ret)) return (false, "");
        bytes memory inner = abi.decode(ret, (bytes));
        if (!_isAbiBytes(inner)) return (false, "");
        return (true, abi.decode(inner, (string)));
    }

    /// @dev A direct `text(node, key)` call; the return must be an ABI-encoded string.
    function _call(address target, bytes calldata data) internal view returns (bool, string memory) {
        (bool ok, bytes memory ret) = _staticcall(target, data);
        if (!ok || !_isAbiBytes(ret)) return (false, "");
        return (true, abi.decode(ret, (string)));
    }

    /// @dev Static call with `FORWARD_GAS` and at most `MAX_FORWARD_RETURN` bytes copied back. A larger return is
    ///      treated as a failure, so the callee cannot make this frame pay for copying an unbounded payload.
    function _staticcall(address target, bytes memory payload) internal view returns (bool ok, bytes memory ret) {
        if (target.code.length == 0) return (false, ret);
        uint256 size;
        assembly ("memory-safe") {
            ok := staticcall(FORWARD_GAS, target, add(payload, 0x20), mload(payload), 0, 0)
            size := returndatasize()
        }
        if (!ok || size > MAX_FORWARD_RETURN) return (false, ret);
        ret = new bytes(size);
        assembly ("memory-safe") {
            returndatacopy(add(ret, 0x20), 0, size)
        }
    }

    /// @dev True if `b` is exactly the ABI encoding of one dynamic `bytes` or `string` value: offset 0x20, a length,
    ///      and that many bytes padded to a word, with nothing outside.
    function _isAbiBytes(bytes memory b) internal pure returns (bool) {
        if (b.length < 64 || b.length % 32 != 0) return false;
        uint256 offset;
        uint256 len;
        assembly ("memory-safe") {
            offset := mload(add(b, 0x20))
            len := mload(add(b, 0x40))
        }
        if (offset != 0x20 || len > b.length) return false;
        return b.length == 64 + ((len + 31) / 32) * 32;
    }

    // ------------------------------------------------------------------
    // Names
    // ------------------------------------------------------------------

    /// @dev Classifies `name` (already validated by `_namehash`). Returns the bound hook if `name` is exactly
    ///      `<label>.<parent>.eth` with a bound label, and whether it is the parent name itself. Anything else
    ///      (sibling with an unbound label, deeper name, other parent) returns (0, false).
    function _match(bytes calldata name) internal view returns (address hook, bool isParent) {
        bytes memory parentSuffix = _parentSuffix();
        if (keccak256(name) == keccak256(parentSuffix)) return (address(0), true);
        uint256 len = uint8(name[0]);
        if (len == 0 || name.length != 1 + len + parentSuffix.length) return (address(0), false);
        if (keccak256(name[1 + len:]) != keccak256(parentSuffix)) return (address(0), false);
        hook = registry.hookOfLabel(keccak256(name[1:1 + len]));
    }

    /// @dev DNS encoding of `<parentLabel>.eth`. The registry rejects an empty parent label at initialization, so an
    ///      uninitialized registry yields a suffix no well-formed hook name can end with.
    function _parentSuffix() internal view returns (bytes memory) {
        bytes memory p = bytes(registry.parentLabel());
        return abi.encodePacked(uint8(p.length), p, uint8(3), "eth", uint8(0));
    }

    /// @dev ENS namehash of a DNS-encoded name. Reverts `InvalidName` unless the name is a sequence of non-empty
    ///      labels ending in exactly one zero byte.
    function _namehash(bytes calldata name) internal pure returns (bytes32 node) {
        uint256 n = name.length;
        if (n == 0) revert InvalidName();
        // First pass: count labels and validate bounds.
        uint256 count;
        uint256 off;
        while (true) {
            if (off >= n) revert InvalidName();
            uint256 len = uint8(name[off]);
            if (len == 0) break;
            off += 1 + len;
            count++;
        }
        if (off + 1 != n) revert InvalidName();
        // Second pass: hash labels, then fold from the last label to the first.
        bytes32[] memory hashes = new bytes32[](count);
        off = 0;
        for (uint256 i; i < count; i++) {
            uint256 len = uint8(name[off]);
            hashes[i] = keccak256(name[off + 1:off + 1 + len]);
            off += 1 + len;
        }
        for (uint256 i = count; i > 0; i--) {
            node = keccak256(abi.encodePacked(node, hashes[i - 1]));
        }
    }

    /// @dev `assay.` prefix, compared case-insensitively so that no casing of a protected key is forwarded.
    function _hasAssayPrefix(bytes memory k) internal pure returns (bool) {
        bytes memory p = "assay.";
        if (k.length < p.length) return false;
        for (uint256 i; i < p.length; i++) {
            bytes1 c = k[i];
            if (c >= "A" && c <= "Z") c = bytes1(uint8(c) + 32);
            if (c != p[i]) return false;
        }
        return true;
    }

    /// @dev Exactly `assay.review.` (lowercase) followed by a non-empty id.
    function _isReviewKey(bytes memory k) internal pure returns (bool) {
        bytes memory p = "assay.review.";
        if (k.length <= p.length) return false;
        for (uint256 i; i < p.length; i++) {
            if (k[i] != p[i]) return false;
        }
        return true;
    }
}
