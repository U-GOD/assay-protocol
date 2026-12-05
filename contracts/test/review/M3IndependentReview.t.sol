// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {AssayResolver} from "../../src/registry/AssayResolver.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IENSv2Registry} from "../../src/interfaces/IENSv2Registry.sol";
import {HookStubDeployer} from "../utils/HookStubDeployer.sol";
import {
    ExtendedRecordsResolver, GasBurnerRecordsResolver, EthRegistryStub
} from "../utils/RecordsResolverStubs.sol";

/// @notice An ordinary storage-backed records resolver (texts keyed by node), the shape of any real resolver.
contract StorageTextResolver {
    mapping(bytes32 => mapping(string => string)) internal texts;

    function setText(bytes32 node, string calldata key, string calldata value) external {
        texts[node][key] = value;
    }

    function resolve(bytes calldata, bytes calldata data) external view returns (bytes memory) {
        (bytes32 node, string memory key) = abi.decode(data[4:], (bytes32, string));
        return abi.encode(texts[node][key]);
    }

    function text(bytes32 node, string calldata key) external view returns (string memory) {
        return texts[node][key];
    }
}

/// @notice A registry that "succeeds" with empty return data for every call (malformed, non-reverting answer).
contract EmptyReturnRegistry {
    fallback() external {
        assembly {
            return(0, 0)
        }
    }
}

/// @notice MODEL (not the real contract) of the record selection of PermissionedResolver at contracts-v2 0f10caf:
///         records are keyed by namehash(name) (`_ensureRecord`, PermissionedResolver.sol L352-360), and a node
///         without a record reads the default record `_recordIds[0]` (`_record`, L381-387), which is created by
///         writing to the root name 0x00. `resolve` uses namehash(name) and ignores the node in data
///         (AbstractRecordResolver.sol L109-131). Write permission is per key, on every name (L221-228).
contract DefaultRecordReviewModel {
    uint256 internal recordCount;
    mapping(bytes32 => uint256) internal recordIds;
    mapping(uint256 => mapping(string => string)) internal texts;
    mapping(bytes32 => address) public writerOf; // keccak(key) => the one account with ROLE_SET_TEXT on that key

    function grant(string calldata key, address w) external {
        writerOf[keccak256(bytes(key))] = w;
    }

    function setText(bytes calldata name, string calldata key, string calldata value) external {
        require(writerOf[keccak256(bytes(key))] == msg.sender, "role");
        bytes32 node = _namehash(name, 0);
        uint256 id = recordIds[node];
        if (id == 0) {
            id = ++recordCount;
            recordIds[node] = id;
        }
        texts[id][key] = value;
    }

    function getRecordId(bytes32 node) external view returns (uint256) {
        return recordIds[node];
    }

    function resolve(bytes calldata name, bytes calldata data) external view returns (bytes memory) {
        (, string memory key) = abi.decode(data[4:], (bytes32, string));
        uint256 id = recordIds[_namehash(name, 0)];
        if (id == 0) id = recordIds[bytes32(0)];
        return abi.encode(texts[id][key]);
    }

    function _namehash(bytes calldata name, uint256 off) internal pure returns (bytes32) {
        uint256 len = uint8(name[off]);
        if (len == 0) return bytes32(0);
        return keccak256(abi.encodePacked(_namehash(name, off + 1 + len), keccak256(name[off + 1:off + 1 + len])));
    }
}

/// @title Independent M3 review: findings IR-02 to IR-04 and checks of suspected issues
/// @notice Offline. Same fixture as test/registry/AssayResolver.t.sol (real registry and vault, stub ENS registries).
///         Written by the independent reviewer as reproductions against 920a8a3 (all passed there, demonstrating the
///         findings); converted to regression tests with the fixes (docs/reviews/M3-independent-review.md).
contract M3IndependentReviewTest is HookStubDeployer {
    uint256 internal constant T0 = 1_800_000_000;
    bytes4 internal constant TEXT = 0x59d1d43c;
    bytes4 internal constant ADDR = 0x3b3b57de;

    AssayRegistry internal registry;
    BondVault internal vault;
    AssayResolver internal resolver;
    EthRegistryStub internal eth;
    EthRegistryStub internal root;
    DefaultRecordReviewModel internal review;

    address internal router = makeAddr("router");
    address internal operator = makeAddr("operator");
    address internal operatorB = makeAddr("operatorB");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal hook;
    address internal hookB;

    function setUp() public {
        vm.warp(T0);
        eth = new EthRegistryStub();
        root = new EthRegistryStub();
        root.set("eth", address(eth), address(0));
        registry = new AssayRegistry(address(eth));
        vault = new BondVault(registry, 0.05 ether);
        review = new DefaultRecordReviewModel();
        resolver = new AssayResolver(registry, IENSv2Registry(address(root)), address(review));
        registry.initialize("assay", address(resolver), router, address(vault));
        eth.set("assay", address(registry), address(resolver));
        eth.setOwner("assay", address(registry));
        vm.deal(operator, 100 ether);
        vm.deal(operatorB, 100 ether);

        hook = _ownableStub(operator, 0);
        vm.prank(operator);
        registry.register("bait", hook, IAssayRegistry.Hallmark(3000, 10, 20, 0), address(0));
        hookB = _ownableStub(operatorB, 1);
        vm.prank(operatorB);
        registry.register("other", hookB, IAssayRegistry.Hallmark(3000, 10, 20, 0), address(0));

        review.grant("assay.review.alice", alice);
        review.grant("assay.review.bob", bob);
    }

    // ------------------------------------------------------------------
    // Helpers (as in AssayResolver.t.sol)
    // ------------------------------------------------------------------

    function _dns(string memory a, string memory b) internal pure returns (bytes memory) {
        return abi.encodePacked(uint8(bytes(a).length), a, uint8(bytes(b).length), b, uint8(0));
    }

    function _name(string memory label) internal pure returns (bytes memory) {
        return abi.encodePacked(uint8(bytes(label).length), label, _dns("assay", "eth"));
    }

    function _node(bytes memory name) internal pure returns (bytes32) {
        return _nodeAt(name, 0);
    }

    function _nodeAt(bytes memory name, uint256 off) internal pure returns (bytes32) {
        uint256 len = uint8(name[off]);
        if (len == 0) return bytes32(0);
        bytes memory label = new bytes(len);
        for (uint256 i; i < len; i++) {
            label[i] = name[off + 1 + i];
        }
        return keccak256(abi.encodePacked(_nodeAt(name, off + 1 + len), keccak256(label)));
    }

    function _text(bytes memory name, string memory key) internal view returns (string memory) {
        return abi.decode(resolver.resolve(name, abi.encodeWithSelector(TEXT, _node(name), key)), (string));
    }

    // ------------------------------------------------------------------
    // IR-03: the forwarding gas cap no longer drops ordinary long records
    // ------------------------------------------------------------------

    /// A plain storage-backed records resolver holding an ordinary string. Before the fix the 100,000-gas cap dropped
    /// every value from 1,448 bytes up while the resolver itself served it. Now a value read from storage passes up to
    /// the return-size bound (3,968 bytes of text through `resolve`), and one more word reads as empty.
    function test_IR03_longStorageRecords_passUpToReturnBound() public {
        StorageTextResolver sr = new StorageTextResolver();
        vm.prank(operator);
        registry.setRecordsResolver(hook, address(sr));
        bytes memory n = _name("bait");
        bytes32 node = _node(n);

        uint256[4] memory sizes = [uint256(1000), 1448, 3000, 3968];
        for (uint256 i; i < sizes.length; i++) {
            string memory v = string(_filled(sizes[i]));
            sr.setText(node, "agent-context", v);
            assertEq(_text(n, "agent-context"), v, "storage-backed value within the return bound passes");
        }
        sr.setText(node, "agent-context", string(_filled(3969)));
        assertEq(bytes(_text(n, "agent-context")).length, 3969, "direct text fallback: 4,064-byte return still fits");
        sr.setText(node, "agent-context", string(_filled(4033)));
        assertEq(_text(n, "agent-context"), "", "over the return bound on both paths");
    }

    function _filled(uint256 size) internal pure returns (bytes memory b) {
        b = new bytes(size);
        for (uint256 i; i < size; i++) {
            b[i] = "a";
        }
    }

    // ------------------------------------------------------------------
    // IR-04: canonicalHook fails closed on a malformed, non-reverting ENS answer
    // ------------------------------------------------------------------

    function test_IR04_canonicalHook_malformedEnsReturn_failsClosed() public {
        EmptyReturnRegistry badRoot = new EmptyReturnRegistry();
        AssayRegistry reg2 = new AssayRegistry(address(eth));
        AssayResolver res2 = new AssayResolver(reg2, IENSv2Registry(address(badRoot)), address(0));
        reg2.initialize("assay", address(res2), router, address(vault));
        address h = _ownableStub(operator, 7);
        vm.prank(operator);
        reg2.register("bait", h, IAssayRegistry.Hallmark(0, 0, 0, 0), address(0));

        // Before the fix this reverted (Solidity try/catch does not catch return-data decoding failures).
        (address got, IAssayRegistry.Status s) = res2.canonicalHook(_name("bait"));
        assertEq(got, address(0));
        assertEq(uint8(s), uint8(IAssayRegistry.Status.None));
        // resolve() itself never consults the ENS registries and is unaffected.
        bytes memory n = _name("bait");
        assertEq(abi.decode(res2.resolve(n, abi.encodeWithSelector(ADDR, _node(n))), (address)), h);
    }

    // ------------------------------------------------------------------
    // IR-02: review default record (model of PermissionedResolver record selection)
    // ------------------------------------------------------------------

    /// A reviewer writing its own key on the root name creates the review resolver's default record. Before the fix
    /// that value was served as the reviewer's review of every hook without its own record, including hooks
    /// registered later, and vanished from a hook as soon as another reviewer wrote anything on it. Now only a name's
    /// own record is ever served.
    function test_IR02_reviewDefaultRecord_neverServed() public {
        vm.prank(alice);
        review.setText(hex"00", "assay.review.alice", "pass");

        assertEq(_text(_name("bait"), "assay.review.alice"), "", "default record not served");
        assertEq(_text(_name("other"), "assay.review.alice"), "");

        address late = _ownableStub(operator, 9);
        vm.prank(operator);
        registry.register("late", late, IAssayRegistry.Hallmark(0, 0, 0, 0), address(0));
        assertEq(_text(_name("late"), "assay.review.alice"), "", "hook registered after the write");

        // Bob reviews `bait`: `bait` gets its own record, which is served; Alice's default value still is not.
        vm.prank(bob);
        review.setText(_name("bait"), "assay.review.bob", "fail:reentrancy");
        assertEq(_text(_name("bait"), "assay.review.bob"), "fail:reentrancy");
        assertEq(_text(_name("bait"), "assay.review.alice"), "");
        // Alice's own review of `other` is served.
        vm.prank(alice);
        review.setText(_name("other"), "assay.review.alice", "pass:static@v1");
        assertEq(_text(_name("other"), "assay.review.alice"), "pass:static@v1");
    }

    /// Documented behavior (IR-02, not changed): a review is attached to a name, not to a hook. A review written for a
    /// name before its label is bound applies to whoever binds the label first (D-019 first come, first served).
    /// Reviewers put the hook address or code hash in the value; clients compare it with `assay.hook` and
    /// `assay.codehash` (docs/OPERATORS.md).
    /// A review written for a name before its label is bound applies to whoever binds the label first (D-019 FCFS).
    function test_IR02_reviewIsBoundToName_documented() public {
        vm.prank(alice);
        review.setText(_name("famous"), "assay.review.alice", "pass:audit");
        assertEq(_text(_name("famous"), "assay.review.alice"), "", "unbound: not served");

        address squatter = makeAddr("squatter");
        address h = _ownableStub(squatter, 11);
        vm.prank(squatter);
        registry.register("famous", h, IAssayRegistry.Hallmark(0, 0, 0, 0), address(0));
        assertEq(_text(_name("famous"), "assay.review.alice"), "pass:audit");
    }

    // ------------------------------------------------------------------
    // Suspected issues shown not exploitable
    // ------------------------------------------------------------------

    /// One operator's hostile records resolver cannot affect another hook's records or their gas.
    function test_NX_hostileOperator_doesNotAffectOtherHooks() public {
        address burner = address(new GasBurnerRecordsResolver());
        address ext = address(new ExtendedRecordsResolver());
        vm.prank(operator);
        registry.setRecordsResolver(hook, burner);
        vm.prank(operatorB);
        registry.setRecordsResolver(hookB, ext);
        bytes memory nb = _name("other");
        uint256 g = gasleft();
        assertEq(_text(nb, "agent-context"), "op:agent-context");
        assertEq(_text(nb, "assay.status"), "registered");
        assertLt(g - gasleft(), 150_000);
    }

    /// No casing of the `assay.` prefix ever reaches the operator, and only exact lowercase review keys reach the
    /// review resolver.
    function testFuzz_NX_protectedPrefixCasing_neverForwarded(uint8 mask, string calldata rest) public {
        address ext = address(new ExtendedRecordsResolver());
        vm.prank(operator);
        registry.setRecordsResolver(hook, ext);
        bytes memory p = bytes("assay.");
        for (uint256 i; i < 5; i++) {
            if ((mask >> i) & 1 == 1) p[i] = bytes1(uint8(p[i]) - 32);
        }
        string memory key = string.concat(string(p), rest);
        string memory v = _text(_name("bait"), key);
        assertTrue(bytes(v).length < 3 || !(bytes(v)[0] == "o" && bytes(v)[1] == "p" && bytes(v)[2] == ":"));
    }

    /// Parent, unbound sibling, deeper and foreign names never reach the review resolver or a records resolver, even
    /// with a default review record present.
    function test_NX_nonHookNames_neverForwarded() public {
        vm.prank(alice);
        review.setText(hex"00", "assay.review.alice", "pass");
        address ext = address(new ExtendedRecordsResolver());
        vm.prank(operator);
        registry.setRecordsResolver(hook, ext);
        bytes[4] memory names = [
            _dns("assay", "eth"),
            _name("nohook"),
            abi.encodePacked(uint8(1), "x", _name("bait")),
            abi.encodePacked(uint8(4), "bait", _dns("other", "eth"))
        ];
        for (uint256 i; i < names.length; i++) {
            assertEq(_text(names[i], "assay.review.alice"), "");
            assertEq(_text(names[i], "agent-context"), "");
            assertEq(_text(names[i], "assay.status"), "");
        }
    }

    /// The canonical check flips with live routing at every read: a stale positive cannot outlive a re-route, and a
    /// re-registration by anyone else (new owner) fails even when routed to Assay.
    function test_NX_canonical_tracksLiveRoutingAndOwner() public {
        bytes memory n = _name("bait");
        (address h,) = resolver.canonicalHook(n);
        assertEq(h, hook);
        eth.set("assay", address(registry), makeAddr("evilResolver"));
        (h,) = resolver.canonicalHook(n);
        assertEq(h, address(0));
        eth.set("assay", address(registry), address(resolver));
        eth.setOwner("assay", makeAddr("reRegistrant"));
        (h,) = resolver.canonicalHook(n);
        assertEq(h, address(0));
    }
}
