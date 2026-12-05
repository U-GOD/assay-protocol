// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title Records resolvers an operator could point its hook at (test utility)
/// @notice Well-behaved and hostile targets for `AssayResolver` forwarding (M3.1). Every stub answers every key with
///         its own value, including `assay.*` keys, so a test can tell whether a protected key was ever forwarded.

/// @notice ENSIP-10 resolver: answers `text` with "op:<key>" through `resolve`.
contract ExtendedRecordsResolver {
    function resolve(bytes calldata, bytes calldata data) external pure returns (bytes memory) {
        (, string memory key) = abi.decode(data[4:], (bytes32, string));
        return abi.encode(string.concat("op:", key));
    }
}

/// @notice Plain resolver without `resolve`: answers `text(node, key)` directly with "plain:<key>".
contract PlainTextResolver {
    function text(bytes32, string calldata key) external pure returns (string memory) {
        return string.concat("plain:", key);
    }
}

/// @notice Reverts on everything.
contract RevertingRecordsResolver {
    fallback() external {
        revert("no");
    }
}

/// @notice Burns all forwarded gas.
contract GasBurnerRecordsResolver {
    fallback() external {
        while (true) {}
    }
}

/// @notice Returns a payload far larger than the forwarding bound.
contract HugeReturnRecordsResolver {
    fallback() external {
        assembly {
            return(0, 100000)
        }
    }
}

/// @notice Returns data that is not a valid ABI encoding of one `bytes` value: a huge length word.
contract MalformedRecordsResolver {
    fallback() external {
        assembly {
            mstore(0, 0x20)
            mstore(0x20, not(0))
            return(0, 0x40)
        }
    }
}

/// @notice `resolve` returns a well-formed `bytes` whose content is not an ABI-encoded string; no `text` either.
contract WrongShapeRecordsResolver {
    function resolve(bytes calldata, bytes calldata) external pure returns (bytes memory) {
        return hex"deadbeef";
    }
}

/// @notice Tries to write state while being forwarded to (only reachable through a static call).
contract StateWritingRecordsResolver {
    uint256 public writes;

    function resolve(bytes calldata, bytes calldata) external returns (bytes memory) {
        writes++;
        return abi.encode("wrote");
    }
}

/// @notice Stand-in for the ENSv2 root or `.eth` registry, for unit tests of the canonical check only. The fork suite
///         (test/fork/AssayEns.fork.t.sol) uses the live registry.
contract EthRegistryStub {
    mapping(bytes32 => address) public subregistry;
    mapping(bytes32 => address) public resolverOf;

    function set(string calldata label, address sub, address res) external {
        subregistry[keccak256(bytes(label))] = sub;
        resolverOf[keccak256(bytes(label))] = res;
    }

    function getSubregistry(string calldata label) external view returns (address) {
        return subregistry[keccak256(bytes(label))];
    }

    function getResolver(string calldata label) external view returns (address) {
        return resolverOf[keccak256(bytes(label))];
    }

    /// Token views: the token id is the label id, and its owner is set per label.
    mapping(uint256 => address) public ownerOf;
    bool public reverting;

    function setOwner(string calldata label, address owner) external {
        ownerOf[uint256(keccak256(bytes(label)))] = owner;
    }

    function setReverting(bool r) external {
        reverting = r;
    }

    function getTokenId(uint256 anyId) external view returns (uint256) {
        require(!reverting, "stub reverts");
        return anyId;
    }

    /// Routing roles on a token: by default only its owner holds them; `setSharedRoles` models another account
    /// holding one (independent review IR-05).
    mapping(uint256 => bool) public sharedRoles;

    function setSharedRoles(string calldata label, bool shared) external {
        sharedRoles[uint256(keccak256(bytes(label)))] = shared;
    }

    function isOnlyAssignee(uint256 tokenId, uint256, address account) external view returns (bool) {
        require(!reverting, "stub reverts");
        return !sharedRoles[tokenId] && ownerOf[tokenId] == account;
    }
}

/// @notice Review resolver stub: answers like `ExtendedRecordsResolver` and reports, per node, whether the node has a
///         record of its own (`getRecordId`, as PermissionedResolver does). Without one, PermissionedResolver would
///         answer from its default record (independent review IR-02).
contract ReviewResolverStub is ExtendedRecordsResolver {
    mapping(bytes32 => uint256) public getRecordId;

    function setRecordId(bytes32 node, uint256 id) external {
        getRecordId[node] = id;
    }
}

/// @notice Returns exactly the bytes it was given, for every call (fuzzing the forwarding decoder).
contract ProgrammableRecordsResolver {
    bytes internal payload;

    function set(bytes calldata p) external {
        payload = p;
    }

    fallback() external {
        bytes memory p = payload;
        assembly {
            return(add(p, 0x20), mload(p))
        }
    }
}

/// @notice Answers `resolve` with a well-formed string of `size` zero bytes, built in memory (no storage reads, so
///         the forwarding gas cap is not what limits it).
contract SizedRecordsResolver {
    uint256 public immutable size;

    constructor(uint256 size_) {
        size = size_;
    }

    function resolve(bytes calldata, bytes calldata) external view returns (bytes memory) {
        return abi.encode(string(new bytes(size)));
    }
}
