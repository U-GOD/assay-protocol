// SPDX-License-Identifier: MIT
// DISPOSABLE G3 SPIKE. Computed resolver: every Assay record is derived from AssayRegistrySpike state.
pragma solidity 0.8.26;

import {AssayRegistrySpike} from "./AssayRegistrySpike.sol";

library NameLib {
    function namehash(bytes memory name, uint256 off) internal pure returns (bytes32 node) {
        uint256 len = uint8(name[off]);
        if (len == 0) return bytes32(0);
        bytes32 lh;
        assembly { lh := keccak256(add(add(name, 0x21), off), len) }
        return keccak256(abi.encodePacked(namehash(name, off + 1 + len), lh));
    }
    function firstLabel(bytes memory name) internal pure returns (string memory label, uint256 next) {
        uint256 len = uint8(name[0]);
        bytes memory b = new bytes(len);
        for (uint256 i; i < len; i++) b[i] = name[1 + i];
        return (string(b), 1 + len);
    }
}

contract AssayResolverSpike {
    AssayRegistrySpike public immutable registry;
    bytes32 public parentNode; // namehash("<parentLabel>.eth")
    address public reviewResolver; // shared PermissionedResolver holding per-reviewer keys

    bytes4 constant TEXT = 0x59d1d43c; // text(bytes32,string)
    bytes4 constant ADDR = 0x3b3b57de; // addr(bytes32)
    bytes4 constant ADDR_COIN = 0xf1cb7e06; // addr(bytes32,uint256)
    bytes4 constant DATA = bytes4(keccak256("data(bytes32,string)")); // ENSIP-24

    error NodeMismatch();
    error UnsupportedSelector(bytes4);

    constructor(AssayRegistrySpike r) { registry = r; }

    function setParentNode(bytes32 n) external {
        require(parentNode == bytes32(0));
        parentNode = n;
    }

    function setReviewResolver(address r) external {
        require(reviewResolver == address(0));
        reviewResolver = r;
    }

    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id == 0x01ffc9a7 || id == 0x9061b923 /* IExtendedResolver */ || id == TEXT || id == ADDR
            || id == ADDR_COIN || id == 0xecbfada3 /* ENSIP-24 */;
    }

    /// ENSIP-10 entry point (URv2 always calls this when supported).
    function resolve(bytes calldata name, bytes calldata data) external view returns (bytes memory) {
        bytes32 node = NameLib.namehash(name, 0);
        bytes4 sel = bytes4(data[:4]);
        if (bytes32(data[4:36]) != node) revert NodeMismatch(); // calldata must target exactly this name

        address hook;
        if (node != parentNode) {
            (string memory label, uint256 next) = NameLib.firstLabel(name);
            if (NameLib.namehash(name, next) == parentNode) {
                hook = registry.hookOfLabel(keccak256(bytes(label)));
            }
            // deeper names or other parents: hook stays 0 => no Assay records ("not an Assay hook name")
        }

        if (sel == ADDR) return abi.encode(hook);
        if (sel == ADDR_COIN) {
            (, uint256 coin) = abi.decode(data[4:], (bytes32, uint256));
            return abi.encode(coin == 60 && hook != address(0) ? abi.encodePacked(hook) : bytes(""));
        }
        if (sel == TEXT) {
            (, string memory key) = abi.decode(data[4:], (bytes32, string));
            if (hook != address(0) && reviewResolver != address(0) && _isReviewKey(key)) {
                // forward reviewer attestations to the shared resolver (exact name, so no wildcard ambiguity)
                (bool ok, bytes memory ret) = reviewResolver.staticcall(abi.encodeWithSelector(0x9061b923, name, data));
                if (!ok) return abi.encode("");
                return abi.decode(ret, (bytes));
            }
            return abi.encode(_text(hook, node, key));
        }
        if (sel == DATA) {
            (, string memory key) = abi.decode(data[4:], (bytes32, string));
            return abi.encode(_data(hook, key));
        }
        revert UnsupportedSelector(sel);
    }

    function _isReviewKey(string memory key) internal pure returns (bool) {
        bytes memory k = bytes(key);
        bytes memory p = "assay.review.";
        if (k.length <= p.length) return false;
        for (uint256 i; i < p.length; i++) if (k[i] != p[i]) return false;
        return true;
    }

    function _status(address hook) internal view returns (AssayRegistrySpike.Status s) {
        if (hook != address(0)) (,, s) = registry.record(hook);
    }

    function _text(address hook, bytes32 node, string memory key) internal view returns (string memory) {
        bytes32 k = keccak256(bytes(key));
        if (node == parentNode && k == keccak256("description")) return "Assay hook namespace (spike)";
        if (hook == address(0)) return "";
        AssayRegistrySpike.Status s = _status(hook);
        if (k == keccak256("assay.status")) {
            return s == AssayRegistrySpike.Status.Active ? "active"
                : s == AssayRegistrySpike.Status.Suspended ? "suspended"
                : s == AssayRegistrySpike.Status.Revoked ? "revoked" : "";
        }
        if (k == keccak256("assay.hook")) return _hex(hook);
        if (k == keccak256("assay.hallmark")) {
            if (s != AssayRegistrySpike.Status.Active) return ""; // withheld unless Active
            AssayRegistrySpike.Hallmark memory h = registry.activeHallmark(hook);
            return string(abi.encodePacked(
                "v", _u(h.version), ";maxLpFeePips=", _u(h.maxLpFeePips),
                ";maxExtraBps0to1=", _u(h.maxExtraBps0to1), ";maxExtraBps1to0=", _u(h.maxExtraBps1to0)));
        }
        return "";
    }

    function _data(address hook, string memory key) internal view returns (bytes memory) {
        if (hook == address(0)) return "";
        if (keccak256(bytes(key)) != keccak256("assay.hallmark")) return "";
        if (_status(hook) != AssayRegistrySpike.Status.Active) return "";
        return abi.encode(registry.activeHallmark(hook));
    }

    function _u(uint256 v) internal pure returns (string memory) {
        if (v == 0) return "0";
        bytes memory b;
        while (v != 0) { b = abi.encodePacked(bytes1(uint8(48 + v % 10)), b); v /= 10; }
        return string(b);
    }

    function _hex(address a) internal pure returns (string memory) {
        bytes memory s = new bytes(42);
        s[0] = "0"; s[1] = "x";
        bytes16 sym = "0123456789abcdef";
        for (uint256 i; i < 20; i++) {
            uint8 b = uint8(uint160(a) >> (8 * (19 - i)));
            s[2 + 2 * i] = sym[b >> 4];
            s[3 + 2 * i] = sym[b & 15];
        }
        return string(s);
    }
}

/// A resolver anyone could set on an unrelated name, impersonating Assay records (wildcard, always "active").
contract FakeAssayResolver {
    function supportsInterface(bytes4 id) external pure returns (bool) {
        return id == 0x01ffc9a7 || id == 0x9061b923 || id == 0x59d1d43c;
    }
    function resolve(bytes calldata, bytes calldata data) external pure returns (bytes memory) {
        (, string memory key) = abi.decode(data[4:], (bytes32, string));
        if (keccak256(bytes(key)) == keccak256("assay.status")) return abi.encode("active");
        if (keccak256(bytes(key)) == keccak256("assay.hallmark")) return abi.encode("v9;maxLpFeePips=0;maxExtraBps0to1=0;maxExtraBps1to0=0");
        return abi.encode("");
    }
}

contract OwnableHookStub {
    address public owner;
    constructor(address o) { owner = o; }
    function transferOwnership(address o) external { require(msg.sender == owner); owner = o; }
}

contract NamerHookStub {
    address immutable namer;
    constructor(address n) { namer = n; }
    function isContractNamer(address a) external view returns (bool) { return a == namer; }
}

contract PlainHookStub {
    function ping() external pure returns (uint256) { return 1; }
}
