// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {AssayResolver} from "../../src/registry/AssayResolver.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IENSv2Registry} from "../../src/interfaces/IENSv2Registry.sol";
import {HookStubDeployer} from "../utils/HookStubDeployer.sol";
import {
    ReviewResolverStub,
    ExtendedRecordsResolver,
    PlainTextResolver,
    RevertingRecordsResolver,
    GasBurnerRecordsResolver,
    HugeReturnRecordsResolver,
    MalformedRecordsResolver,
    WrongShapeRecordsResolver,
    StateWritingRecordsResolver,
    ProgrammableRecordsResolver,
    SizedRecordsResolver,
    EthRegistryStub
} from "../utils/RecordsResolverStubs.sol";

/// @title AssayResolver unit tests (M3.1)
/// @notice Real registry and real vault; the `.eth` registry is a stub (only `canonicalHook` reads it). The live
///         ENSv2 path through the Universal Resolver is covered by test/fork/AssayEns.fork.t.sol.
contract AssayResolverTest is HookStubDeployer {
    uint256 internal constant T0 = 1_800_000_000;
    bytes4 internal constant ADDR = 0x3b3b57de;
    bytes4 internal constant ADDR_COIN = 0xf1cb7e06;
    bytes4 internal constant TEXT = 0x59d1d43c;
    bytes4 internal constant DATA = 0xecbfada3;
    bytes4 internal constant CONTENTHASH = 0xbc1c58d1;

    AssayRegistry internal registry;
    BondVault internal vault;
    AssayResolver internal resolver;
    EthRegistryStub internal eth;
    EthRegistryStub internal root;
    ReviewResolverStub internal review;

    address internal router = makeAddr("router");
    address internal operator = makeAddr("operator");
    address internal stranger = makeAddr("stranger");
    address internal reporter = makeAddr("reporter");
    address internal hook;

    function setUp() public {
        vm.warp(T0);
        eth = new EthRegistryStub();
        root = new EthRegistryStub();
        root.set("eth", address(eth), address(0));
        registry = new AssayRegistry(address(eth));
        vault = new BondVault(registry, 0.05 ether);
        review = new ReviewResolverStub();
        resolver = new AssayResolver(registry, IENSv2Registry(address(root)), address(review));
        registry.initialize("assay", address(resolver), router, address(vault));
        eth.set("assay", address(registry), address(resolver));
        eth.setOwner("assay", address(registry));
        vm.deal(operator, 100 ether);

        hook = _ownableStub(operator, 0);
        vm.prank(operator);
        registry.register("bait", hook, IAssayRegistry.Hallmark(3000, 10, 20, 0), address(0));
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    function _dns(string memory a, string memory b) internal pure returns (bytes memory) {
        return abi.encodePacked(uint8(bytes(a).length), a, uint8(bytes(b).length), b, uint8(0));
    }

    function _name(string memory label) internal pure returns (bytes memory) {
        return abi.encodePacked(uint8(bytes(label).length), label, _dns("assay", "eth"));
    }

    /// Independent namehash (recursive over the DNS encoding), used to build calldata.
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

    function _addr(bytes memory name) internal view returns (address) {
        return abi.decode(resolver.resolve(name, abi.encodeWithSelector(ADDR, _node(name))), (address));
    }

    function _addrCoin(bytes memory name, uint256 coin) internal view returns (bytes memory) {
        return abi.decode(resolver.resolve(name, abi.encodeWithSelector(ADDR_COIN, _node(name), coin)), (bytes));
    }

    function _data(bytes memory name, string memory key) internal view returns (bytes memory) {
        return abi.decode(resolver.resolve(name, abi.encodeWithSelector(DATA, _node(name), key)), (bytes));
    }

    function _activate() internal {
        vm.startPrank(operator);
        vault.bond{value: 1 ether}(hook);
        registry.activate(hook);
        vm.stopPrank();
    }

    function _violation() internal {
        vm.prank(router);
        registry.recordViolation(hook, reporter, bytes32("evidence"));
    }

    function _assertWithheld(bytes memory n) internal view {
        assertEq(_text(n, "assay.hallmark"), "");
        assertEq(_text(n, "assay.pending"), "");
        assertEq(_data(n, "assay.hallmark").length, 0);
        assertEq(_text(n, "assay.guardable"), "false");
    }

    function _assertIdentity(bytes memory n) internal view {
        assertEq(_addr(n), hook, "addr");
        assertEq(_addrCoin(n, 60), abi.encodePacked(hook), "addr(60)");
        assertEq(_text(n, "assay.hook"), vm.toLowercase(vm.toString(hook)));
        assertEq(_text(n, "assay.operator"), vm.toLowercase(vm.toString(operator)));
        assertEq(_text(n, "assay.codehash"), vm.toString(hook.codehash));
    }

    // ------------------------------------------------------------------
    // Records in every status
    // ------------------------------------------------------------------

    function test_records_registered() public view {
        bytes memory n = _name("bait");
        _assertIdentity(n);
        assertEq(_text(n, "assay.status"), "registered");
        assertEq(_text(n, "assay.strikes"), "0");
        assertEq(_text(n, "assay.bond"), "0");
        assertEq(_text(n, "assay.revocation"), "");
        _assertWithheld(n);
    }

    function test_records_active() public {
        _activate();
        bytes memory n = _name("bait");
        _assertIdentity(n);
        assertEq(_text(n, "assay.status"), "active");
        assertEq(_text(n, "assay.hallmark"), "v1;maxLpFeePips=3000;maxExtraBps0to1=10;maxExtraBps1to0=20");
        IAssayRegistry.Hallmark memory h = abi.decode(_data(n, "assay.hallmark"), (IAssayRegistry.Hallmark));
        assertEq(h.maxLpFeePips, 3000);
        assertEq(h.maxExtraBps1to0, 20);
        assertEq(h.version, 1);
        assertEq(_text(n, "assay.pending"), "");
        assertEq(_text(n, "assay.guardable"), "true");
        assertEq(_text(n, "assay.bond"), "1000000000000000000");
        assertEq(_data(n, "assay.status").length, 0, "data() serves only assay.hallmark");
    }

    function test_records_suspended() public {
        _activate();
        _violation();
        bytes memory n = _name("bait");
        _assertIdentity(n);
        assertEq(_text(n, "assay.status"), "suspended");
        assertEq(_text(n, "assay.strikes"), "1");
        assertEq(_text(n, "assay.bond"), "0", "frozen bond is not an active bond");
        assertEq(_text(n, "assay.revocation"), "");
        _assertWithheld(n);
    }

    function test_records_reinstated_isRegisteredUntilReactivated() public {
        _activate();
        _violation();
        vm.warp(T0 + 2 days);
        vault.settle(hook);
        vm.prank(operator);
        registry.reinstate(hook);
        bytes memory n = _name("bait");
        assertEq(_text(n, "assay.status"), "registered");
        assertEq(_text(n, "assay.strikes"), "1");
        _assertWithheld(n);
        vm.startPrank(operator);
        vault.bond{value: 1 ether}(hook);
        registry.activate(hook);
        vm.stopPrank();
        assertEq(_text(n, "assay.status"), "active");
        assertEq(_text(n, "assay.guardable"), "true");
    }

    function test_records_revokedByViolations() public {
        uint256 t = T0;
        for (uint256 i; i < 3; i++) {
            _activate();
            _violation();
            t += 2 days;
            vm.warp(t);
            vault.settle(hook);
            if (i < 2) {
                vm.prank(operator);
                registry.reinstate(hook);
            }
        }
        bytes memory n = _name("bait");
        _assertIdentity(n);
        assertEq(_text(n, "assay.status"), "revoked");
        assertEq(_text(n, "assay.revocation"), "violations");
        assertEq(_text(n, "assay.strikes"), "3");
        _assertWithheld(n);
    }

    function test_records_retired() public {
        _activate();
        vm.prank(operator);
        registry.retire(hook);
        bytes memory n = _name("bait");
        _assertIdentity(n);
        assertEq(_text(n, "assay.status"), "revoked");
        assertEq(_text(n, "assay.revocation"), "retired");
        assertEq(_text(n, "assay.strikes"), "0");
        _assertWithheld(n);
    }

    function test_retiredFromRegistered_andLabelNeverReused() public {
        vm.prank(operator);
        registry.retire(hook);
        address other = _ownableStub(stranger, 1);
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.LabelTaken.selector);
        registry.register("bait", other, IAssayRegistry.Hallmark(0, 0, 0, 0), address(0));
        bytes memory n = _name("bait");
        assertEq(_addr(n), hook, "the label still names the retired hook");
        assertEq(_text(n, "assay.revocation"), "retired");
        assertEq(registry.getResolver("bait"), address(resolver), "never a null resolver (D-007)");
    }

    // ------------------------------------------------------------------
    // No stale records: changes appear without any transaction on the resolver
    // ------------------------------------------------------------------

    function test_pendingLoosening_visible_thenPromotedWithoutTransaction() public {
        _activate();
        vm.prank(operator);
        registry.proposeHallmark(hook, IAssayRegistry.Hallmark(5000, 10, 20, 0));
        bytes memory n = _name("bait");
        assertEq(_text(n, "assay.hallmark"), "v1;maxLpFeePips=3000;maxExtraBps0to1=10;maxExtraBps1to0=20");
        assertEq(
            _text(n, "assay.pending"),
            string.concat("v2;maxLpFeePips=5000;maxExtraBps0to1=10;maxExtraBps1to0=20;eta=", vm.toString(T0 + 2 days))
        );
        vm.warp(T0 + 2 days - 1);
        assertEq(_text(n, "assay.hallmark"), "v1;maxLpFeePips=3000;maxExtraBps0to1=10;maxExtraBps1to0=20");
        vm.warp(T0 + 2 days);
        assertEq(_text(n, "assay.hallmark"), "v2;maxLpFeePips=5000;maxExtraBps0to1=10;maxExtraBps1to0=20");
        assertEq(_text(n, "assay.pending"), "");
        assertEq(abi.decode(_data(n, "assay.hallmark"), (IAssayRegistry.Hallmark)).maxLpFeePips, 5000);
    }

    function test_tightening_isImmediate() public {
        _activate();
        vm.prank(operator);
        registry.proposeHallmark(hook, IAssayRegistry.Hallmark(500, 5, 5, 0));
        assertEq(_text(_name("bait"), "assay.hallmark"), "v2;maxLpFeePips=500;maxExtraBps0to1=5;maxExtraBps1to0=5");
    }

    function test_unbonding_guardableUntilWithdrawable() public {
        _activate();
        vm.prank(operator);
        vault.beginUnbond(hook);
        bytes memory n = _name("bait");
        assertEq(_text(n, "assay.guardable"), "true", "bond counts until withdrawable (F-03)");
        vm.warp(T0 + 3 days);
        assertEq(_text(n, "assay.status"), "active", "registry status is unchanged");
        assertEq(_text(n, "assay.guardable"), "false", "the router would refuse: NotBonded");
        assertEq(_text(n, "assay.bond"), "0");
    }

    function test_codeChange_guardableFalse() public {
        _activate();
        vm.etch(hook, hex"00");
        bytes memory n = _name("bait");
        assertEq(_text(n, "assay.status"), "active");
        assertEq(_text(n, "assay.guardable"), "false", "the router would refuse: CodeHashMismatch");
        assertTrue(keccak256(bytes(_text(n, "assay.codehash"))) != keccak256(bytes(vm.toString(hook.codehash))));
    }

    /// `assay.guardable` is exactly the router's own precondition (status, code hash, bond), over random histories.
    function testFuzz_guardableMatchesGuardView(uint8 steps, uint256 seed) public {
        steps = uint8(bound(steps, 0, 12));
        uint256 t = T0;
        for (uint256 i; i < steps; i++) {
            uint256 action = uint256(keccak256(abi.encode(seed, i))) % 6;
            vm.startPrank(operator);
            if (action == 0) {
                try vault.bond{value: 0.1 ether}(hook) {} catch {}
            }
            if (action == 1) {
                try registry.activate(hook) {} catch {}
            }
            if (action == 2) {
                try vault.beginUnbond(hook) {} catch {}
            }
            if (action == 3) {
                try registry.reinstate(hook) {} catch {}
            }
            vm.stopPrank();
            if (action == 4) {
                vm.prank(router);
                try registry.recordViolation(hook, reporter, bytes32(i)) {} catch {}
            }
            if (action == 5) {
                t += 1 days;
                vm.warp(t);
                try vault.settle(hook) {} catch {}
            }
            (IAssayRegistry.Status s,, bool codeMatches, bool bonded) = registry.guardView(hook);
            bool guardable = s == IAssayRegistry.Status.Active && codeMatches && bonded;
            assertEq(_text(_name("bait"), "assay.guardable"), guardable ? "true" : "false");
            string memory st = _text(_name("bait"), "assay.status");
            assertEq(keccak256(bytes(st)) == keccak256("active"), s == IAssayRegistry.Status.Active);
            assertEq(bytes(_text(_name("bait"), "assay.hallmark")).length > 0, s == IAssayRegistry.Status.Active);
        }
    }

    // ------------------------------------------------------------------
    // Which names get records (I-13)
    // ------------------------------------------------------------------

    function test_parentName_descriptionOnly() public {
        _activate();
        bytes memory p = _dns("assay", "eth");
        assertEq(_text(p, "description"), "Assay hook namespace");
        assertEq(_text(p, "assay.status"), "");
        assertEq(_text(p, "assay.hook"), "");
        assertEq(_addr(p), address(0));
        assertEq(_data(p, "assay.hallmark").length, 0);
    }

    function test_unboundSibling_deeperName_otherParent_getNothing() public {
        _activate();
        bytes[5] memory names = [
            _name("nohook"),
            abi.encodePacked(uint8(1), "x", _name("bait")), // deeper
            abi.encodePacked(uint8(4), "bait", _dns("other", "eth")), // other parent
            abi.encodePacked(uint8(4), "bait", uint8(5), "assay", uint8(3), "xyz", uint8(0)), // other TLD
            abi.encodePacked(uint8(4), "Bait", _dns("assay", "eth")) // not normalized
        ];
        for (uint256 i; i < names.length; i++) {
            assertEq(_addr(names[i]), address(0));
            assertEq(_addrCoin(names[i], 60).length, 0);
            assertEq(_text(names[i], "assay.status"), "");
            assertEq(_text(names[i], "assay.hallmark"), "");
            assertEq(_text(names[i], "description"), "");
            assertEq(_data(names[i], "assay.hallmark").length, 0);
        }
    }

    function test_addrCoin_onlyEth() public view {
        assertEq(_addrCoin(_name("bait"), 60), abi.encodePacked(hook));
        assertEq(_addrCoin(_name("bait"), 0).length, 0);
        assertEq(_addrCoin(_name("bait"), 2147483658).length, 0); // ENSIP-11 coin type for an L2
    }

    function test_nodeMismatch_reverts() public {
        bytes memory n = _name("bait");
        bytes memory wrong = abi.encodeWithSelector(TEXT, _node(_name("other")), "assay.status");
        vm.expectRevert(AssayResolver.NodeMismatch.selector);
        resolver.resolve(n, wrong);
        // The parent's node with a hook name, and a hook's node with the parent name.
        vm.expectRevert(AssayResolver.NodeMismatch.selector);
        resolver.resolve(n, abi.encodeWithSelector(ADDR, _node(_dns("assay", "eth"))));
        vm.expectRevert(AssayResolver.NodeMismatch.selector);
        resolver.resolve(_dns("assay", "eth"), abi.encodeWithSelector(ADDR, _node(n)));
    }

    function test_malformedInput_reverts() public {
        bytes memory n = _name("bait");
        vm.expectRevert(AssayResolver.InvalidData.selector);
        resolver.resolve(n, abi.encodePacked(ADDR));
        vm.expectRevert(AssayResolver.InvalidData.selector);
        resolver.resolve(n, abi.encodePacked(ADDR_COIN, _node(n)));

        bytes[5] memory bad = [
            bytes(""),
            abi.encodePacked(uint8(4), "bait"), // no terminator
            abi.encodePacked(uint8(9), "bait", uint8(0)), // length past the end
            abi.encodePacked(n, uint8(0)), // trailing byte after the root
            abi.encodePacked(uint8(4), "bait", uint8(5), "assay") // truncated
        ];
        for (uint256 i; i < bad.length; i++) {
            vm.expectRevert(AssayResolver.InvalidName.selector);
            resolver.resolve(bad[i], abi.encodeWithSelector(ADDR, bytes32(0)));
        }
    }

    function test_unsupportedSelector_failsClosed() public {
        bytes memory n = _name("bait");
        vm.expectRevert(abi.encodeWithSelector(AssayResolver.UnsupportedSelector.selector, CONTENTHASH));
        resolver.resolve(n, abi.encodeWithSelector(CONTENTHASH, _node(n)));
    }

    function test_supportsInterface() public view {
        assertTrue(resolver.supportsInterface(0x9061b923));
        assertTrue(resolver.supportsInterface(TEXT));
        assertTrue(resolver.supportsInterface(ADDR));
        assertTrue(resolver.supportsInterface(ADDR_COIN));
        assertTrue(resolver.supportsInterface(DATA));
        assertTrue(resolver.supportsInterface(0x01ffc9a7));
        assertFalse(resolver.supportsInterface(CONTENTHASH));
        assertFalse(resolver.supportsInterface(0xffffffff));
    }

    /// Arbitrary bytes as a name: the resolver either rejects them (InvalidName, NodeMismatch) or answers empty;
    /// it never panics and never attributes them to the bound hook.
    function testFuzz_arbitraryNames(bytes calldata name, bytes32 node) public {
        bytes memory data = abi.encodeWithSelector(TEXT, node, "assay.status");
        try resolver.resolve(name, data) returns (bytes memory ret) {
            if (keccak256(name) != keccak256(_name("bait"))) assertEq(abi.decode(ret, (string)), "");
        } catch (bytes memory err) {
            bytes4 sel = bytes4(err);
            assertTrue(sel == AssayResolver.InvalidName.selector || sel == AssayResolver.NodeMismatch.selector);
        }
    }

    function testFuzz_unboundLabelsGetNothing(string calldata label) public view {
        vm.assume(bytes(label).length > 0 && bytes(label).length < 64);
        vm.assume(keccak256(bytes(label)) != keccak256("bait"));
        bytes memory n = _name(label);
        assertEq(_addr(n), address(0));
        assertEq(_text(n, "assay.status"), "");
        (address h,) = resolver.canonicalHook(n);
        assertEq(h, address(0));
    }

    // ------------------------------------------------------------------
    // Forwarding (operator records and reviewers)
    // ------------------------------------------------------------------

    function test_forward_unset_isEmpty() public view {
        assertEq(_text(_name("bait"), "agent-context"), "");
        assertEq(_text(_name("bait"), "url"), "");
    }

    function test_forward_extendedAndPlainResolvers() public {
        vm.startPrank(operator);
        registry.setRecordsResolver(hook, address(new ExtendedRecordsResolver()));
        assertEq(_text(_name("bait"), "agent-context"), "op:agent-context");
        registry.setRecordsResolver(hook, address(new PlainTextResolver()));
        assertEq(_text(_name("bait"), "agent-endpoint[mcp]"), "plain:agent-endpoint[mcp]");
        registry.setRecordsResolver(hook, address(0));
        vm.stopPrank();
        assertEq(_text(_name("bait"), "agent-context"), "", "a change is visible immediately");
    }

    /// The operator's resolver answers every key, but no `assay.` key, in any casing, ever reaches it.
    function test_forward_neverForAssayKeys() public {
        _activate();
        address rr = address(new ExtendedRecordsResolver());
        vm.prank(operator);
        registry.setRecordsResolver(hook, rr);
        bytes memory n = _name("bait");
        assertEq(_text(n, "assay.status"), "active");
        string[6] memory protected_ =
            ["assay.unknown", "ASSAY.status", "Assay.hallmark", "aSSaY.guardable", "assay.", "Assay.Review.r1"];
        for (uint256 i; i < protected_.length; i++) {
            assertEq(_text(n, protected_[i]), "", protected_[i]);
        }
        assertEq(_text(n, "assay"), "op:assay", "only the dotted prefix is protected");
    }

    function test_forward_reviewKeysOnlyFromReviewResolver() public {
        address rr = address(new PlainTextResolver());
        vm.prank(operator);
        registry.setRecordsResolver(hook, rr);
        bytes memory n = _name("bait");
        // IR-02: no record of its own in the review resolver, so its default record is never served.
        assertEq(_text(n, "assay.review.r1"), "", "no own record");
        review.setRecordId(_node(n), 1);
        assertEq(_text(n, "assay.review.r1"), "op:assay.review.r1", "served by the review resolver");
        assertEq(_text(n, "assay.review."), "", "empty reviewer id");
        // Unbound names are never forwarded anywhere.
        assertEq(_text(_name("nohook"), "assay.review.r1"), "");
        assertEq(_text(_name("nohook"), "agent-context"), "");

        AssayResolver noReview = new AssayResolver(registry, IENSv2Registry(address(root)), address(0));
        bytes memory data = abi.encodeWithSelector(TEXT, _node(n), "assay.review.r1");
        assertEq(abi.decode(noReview.resolve(n, data), (string)), "");
    }

    function test_forward_hostileRecordsResolvers_yieldEmpty_boundedGas() public {
        address[7] memory hostile = [
            address(new RevertingRecordsResolver()),
            address(new GasBurnerRecordsResolver()),
            address(new HugeReturnRecordsResolver()),
            address(new MalformedRecordsResolver()),
            address(new WrongShapeRecordsResolver()),
            address(new StateWritingRecordsResolver()),
            makeAddr("codeless")
        ];
        _activate();
        bytes memory n = _name("bait");
        for (uint256 i; i < hostile.length; i++) {
            vm.prank(operator);
            registry.setRecordsResolver(hook, hostile[i]);
            uint256 g = gasleft();
            assertEq(_text(n, "agent-context"), "");
            assertLt(g - gasleft(), 2 * resolver.FORWARD_GAS() + 100_000, "two capped forwards plus overhead");
            // Protocol records are unaffected by a hostile records resolver.
            assertEq(_text(n, "assay.status"), "active");
            assertEq(_text(n, "assay.hallmark"), "v1;maxLpFeePips=3000;maxExtraBps0to1=10;maxExtraBps1to0=20");
        }
        assertEq(StateWritingRecordsResolver(hostile[5]).writes(), 0);
    }

    /// Any return payload from the operator's resolver yields either a valid string or empty, never a revert, and
    /// never changes a protocol record.
    function testFuzz_forward_arbitraryReturnPayload(bytes calldata payload) public {
        _activate();
        ProgrammableRecordsResolver pr = new ProgrammableRecordsResolver();
        pr.set(payload);
        vm.prank(operator);
        registry.setRecordsResolver(hook, address(pr));
        bytes memory n = _name("bait");
        _text(n, "agent-context"); // must not revert
        assertEq(_text(n, "assay.status"), "active");
        assertEq(_text(n, "assay.guardable"), "true");
    }

    /// A well-formed answer of any content up to the bound is passed through unchanged.
    function testFuzz_forward_validStringPassesThrough(string calldata value) public {
        vm.assume(bytes(value).length <= 2000);
        ProgrammableRecordsResolver pr = new ProgrammableRecordsResolver();
        pr.set(abi.encode(abi.encode(value))); // resolve(name, data) shape
        vm.prank(operator);
        registry.setRecordsResolver(hook, address(pr));
        assertEq(_text(_name("bait"), "agent-context"), value);
    }

    /// The return bound applies to well-formed answers too: a 3,800-byte value (3,936 bytes returned) passes, a
    /// 4,000-byte value (4,128 bytes returned, over MAX_FORWARD_RETURN) reads as empty.
    function test_forward_returnBound() public {
        vm.startPrank(operator);
        registry.setRecordsResolver(hook, address(new SizedRecordsResolver(3800)));
        assertEq(_text(_name("bait"), "agent-context"), string(new bytes(3800)));
        registry.setRecordsResolver(hook, address(new SizedRecordsResolver(4000)));
        assertEq(_text(_name("bait"), "agent-context"), "");
        vm.stopPrank();
    }

    // ------------------------------------------------------------------
    // Unauthorized updates
    // ------------------------------------------------------------------

    function test_onlyOperatorChangesForwarding() public {
        address forged = address(new ExtendedRecordsResolver());
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.setRecordsResolver(hook, forged);
        vm.prank(hook);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.setRecordsResolver(hook, forged);
        // Forwarding to AssayResolver or the registry is refused (recursion).
        vm.startPrank(operator);
        vm.expectRevert(IAssayRegistry.InvalidAddress.selector);
        registry.setRecordsResolver(hook, address(resolver));
        vm.expectRevert(IAssayRegistry.InvalidAddress.selector);
        registry.setRecordsResolver(hook, address(registry));
        vm.stopPrank();
        assertEq(_text(_name("bait"), "agent-context"), "");
    }

    function test_noWritableState() public view {
        assertEq(address(resolver.registry()), address(registry));
        assertEq(resolver.reviewResolver(), address(review));
    }

    // ------------------------------------------------------------------
    // Canonical check (D-024)
    // ------------------------------------------------------------------

    function test_canonicalHook_positive_everyStatus() public {
        bytes memory n = _name("bait");
        (address h, IAssayRegistry.Status s) = resolver.canonicalHook(n);
        assertEq(h, hook);
        assertEq(uint8(s), uint8(IAssayRegistry.Status.Registered));
        _activate();
        _violation();
        (h, s) = resolver.canonicalHook(n);
        assertEq(h, hook);
        assertEq(uint8(s), uint8(IAssayRegistry.Status.Suspended));
    }

    function test_canonicalHook_rejectsNonCanonical() public {
        bytes[4] memory names = [
            _dns("assay", "eth"),
            _name("nohook"),
            abi.encodePacked(uint8(1), "x", _name("bait")),
            abi.encodePacked(uint8(4), "bait", _dns("other", "eth"))
        ];
        for (uint256 i; i < names.length; i++) {
            (address h, IAssayRegistry.Status s) = resolver.canonicalHook(names[i]);
            assertEq(h, address(0));
            assertEq(uint8(s), uint8(IAssayRegistry.Status.None));
        }
        vm.expectRevert(AssayResolver.InvalidName.selector);
        resolver.canonicalHook(hex"04626169");
    }

    /// If the parent name stops routing to Assay (expired and re-registered, or misconfigured), nothing is canonical.
    function test_canonicalHook_parentRerouted() public {
        bytes memory n = _name("bait");
        eth.set("assay", makeAddr("attackerRegistry"), address(resolver));
        (address h,) = resolver.canonicalHook(n);
        assertEq(h, address(0), "subregistry changed");
        eth.set("assay", address(registry), makeAddr("attackerResolver"));
        (h,) = resolver.canonicalHook(n);
        assertEq(h, address(0), "parent resolver changed");
        eth.set("assay", address(0), address(0));
        (h,) = resolver.canonicalHook(n);
        assertEq(h, address(0), "parent expired");
    }

    /// A second AssayResolver pointed at the real registry is not the wired one, so it never vouches.
    function test_canonicalHook_unwiredResolverInstance() public {
        AssayResolver copy = new AssayResolver(registry, IENSv2Registry(address(root)), address(0));
        (address h,) = copy.canonicalHook(_name("bait"));
        assertEq(h, address(0));
        // It does serve the same computed records: they are true statements about registry state.
        bytes memory n = _name("bait");
        bytes memory data = abi.encodeWithSelector(TEXT, _node(n), "assay.status");
        assertEq(abi.decode(copy.resolve(n, data), (string)), "registered");
    }

    /// Review finding R-01: routing to Assay is not enough; the registry must own the parent token.
    function test_canonicalHook_R01_parentOwnedByAnother() public {
        bytes memory n = _name("bait");
        eth.setOwner("assay", stranger);
        (address h,) = resolver.canonicalHook(n);
        assertEq(h, address(0), "routed to Assay but owned by someone else");
        eth.setOwner("assay", address(registry));
        (h,) = resolver.canonicalHook(n);
        assertEq(h, hook);
    }

    /// Review finding R-02: the root must still route `eth` to the `.eth` registry the Assay registry was built on.
    function test_canonicalHook_R02_rootReroutesEth() public {
        bytes memory n = _name("bait");
        root.set("eth", makeAddr("newEthRegistry"), address(0));
        (address h,) = resolver.canonicalHook(n);
        assertEq(h, address(0));
        root.set("eth", address(eth), address(0));
        (h,) = resolver.canonicalHook(n);
        assertEq(h, hook);
    }

    /// Independent review IR-05: owning the parent is not enough if another account can still re-route it.
    function test_canonicalHook_IR05_routingRolesHeldByAnother() public {
        bytes memory n = _name("bait");
        eth.setSharedRoles("assay", true);
        (address h,) = resolver.canonicalHook(n);
        assertEq(h, address(0), "another account holds a routing role on the parent");
        eth.setSharedRoles("assay", false);
        (h,) = resolver.canonicalHook(n);
        assertEq(h, hook);
    }

    /// A reverting ENS registry makes the check fail closed instead of reverting.
    function test_canonicalHook_ensRevert_failsClosed() public {
        eth.setReverting(true);
        (address h, IAssayRegistry.Status s) = resolver.canonicalHook(_name("bait"));
        assertEq(h, address(0));
        assertEq(uint8(s), uint8(IAssayRegistry.Status.None));
    }

    function test_constructor_rejectsZeroRegistry() public {
        vm.expectRevert(IAssayRegistry.InvalidAddress.selector);
        new AssayResolver(AssayRegistry(address(0)), IENSv2Registry(address(root)), address(0));
        vm.expectRevert(IAssayRegistry.InvalidAddress.selector);
        new AssayResolver(registry, IENSv2Registry(address(0)), address(0));
    }

    function test_hookScope_unaffected() public view {
        // The resolver serves only registered hooks, so D-023 rejections never get a name.
        assertEq(uint160(hook) & registry.REJECTED_HOOK_FLAGS(), 0);
        assertEq(uint160(hook) & Hooks.ALL_HOOK_MASK, SUPPORTED_STUB_FLAGS);
    }
}
