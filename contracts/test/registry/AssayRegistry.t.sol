// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IENSv2Registry} from "../../src/interfaces/IENSv2Registry.sol";
import {MockBondVault} from "../utils/MockBondVault.sol";
import {HookStubDeployer} from "../utils/HookStubDeployer.sol";
import {
    OwnableHookStub,
    ContractNamerHookStub,
    RevertingOwnerHookStub,
    PlainHookStub,
    SelfRegisteringHookStub
} from "../utils/NamerStubs.sol";

/// @title AssayRegistry unit and fuzz tests (milestone M2.1)
/// @notice Covers invariants I-6 (router-only violations), I-7 (operator and namer authorization), I-8 (timelock),
///         I-11 (code hash), I-12 (resolver in every status) and I-14 (no rewiring).
contract AssayRegistryTest is HookStubDeployer {
    AssayRegistry internal registry;
    MockBondVault internal vault;

    address internal ethRegistry = makeAddr("ethRegistry");
    address internal resolver = makeAddr("assayResolver");
    address internal router = makeAddr("router");
    address internal operator = makeAddr("operator");
    address internal stranger = makeAddr("stranger");
    address internal reporter = makeAddr("reporter");

    OwnableHookStub internal hook;

    IAssayRegistry.Status internal constant NONE = IAssayRegistry.Status.None;
    IAssayRegistry.Status internal constant REGISTERED = IAssayRegistry.Status.Registered;
    IAssayRegistry.Status internal constant ACTIVE = IAssayRegistry.Status.Active;
    IAssayRegistry.Status internal constant SUSPENDED = IAssayRegistry.Status.Suspended;
    IAssayRegistry.Status internal constant REVOKED = IAssayRegistry.Status.Revoked;

    /// @dev Every test starts at T0. Tests compute times from T0 instead of reading block.timestamp, because under
    ///      via_ir a TIMESTAMP read in the test contract can be reordered or reused across vm.warp.
    uint256 internal constant T0 = 1_800_000_000;

    function setUp() public {
        vm.warp(T0);
        registry = new AssayRegistry(ethRegistry);
        vault = new MockBondVault();
        vault.setRegistry(address(registry));
        registry.initialize("assay", resolver, router, address(vault));
        hook = OwnableHookStub(_ownableStub(operator, 0));
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    function _h(uint24 fee, uint16 a, uint16 b) internal pure returns (IAssayRegistry.Hallmark memory) {
        return IAssayRegistry.Hallmark(fee, a, b, 0);
    }

    function _register(address h, string memory label) internal {
        vm.prank(operator);
        registry.register(label, h, _h(3000, 10, 10), address(0));
    }

    function _registerAndActivate(address h, string memory label) internal {
        _register(h, label);
        vault.setBonded(h, true);
        vm.prank(operator);
        registry.activate(h);
    }

    function _status(address h) internal view returns (IAssayRegistry.Status) {
        return registry.statusOf(h);
    }

    function _assertStatus(address h, IAssayRegistry.Status expected) internal view {
        assertEq(uint8(_status(h)), uint8(expected), "status");
    }

    function _assertHallmark(IAssayRegistry.Hallmark memory h, uint24 fee, uint16 a, uint16 b, uint32 v)
        internal
        pure
    {
        assertEq(uint256(h.maxLpFeePips), fee, "maxLpFeePips");
        assertEq(uint256(h.maxExtraBps0to1), a, "maxExtraBps0to1");
        assertEq(uint256(h.maxExtraBps1to0), b, "maxExtraBps1to0");
        assertEq(uint256(h.version), v, "version");
    }

    // ------------------------------------------------------------------
    // Construction and wiring (I-14)
    // ------------------------------------------------------------------

    function test_constructor_rejectsZeroEthRegistry() public {
        vm.expectRevert(IAssayRegistry.InvalidAddress.selector);
        new AssayRegistry(address(0));
    }

    function test_initialize_onlyOnce() public {
        vm.expectRevert(IAssayRegistry.AlreadyInitialized.selector);
        registry.initialize("other", resolver, router, address(vault));
    }

    function test_initialize_onlyDeployer() public {
        AssayRegistry r = new AssayRegistry(ethRegistry);
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotDeployer.selector);
        r.initialize("assay", resolver, router, address(vault));
    }

    function test_initialize_rejectsZeroAddressesAndBadLabel() public {
        AssayRegistry r = new AssayRegistry(ethRegistry);
        vm.expectRevert(IAssayRegistry.InvalidAddress.selector);
        r.initialize("assay", address(0), router, address(vault));
        vm.expectRevert(IAssayRegistry.InvalidAddress.selector);
        r.initialize("assay", resolver, address(0), address(vault));
        vm.expectRevert(IAssayRegistry.InvalidAddress.selector);
        r.initialize("assay", resolver, router, address(0));
        vm.expectRevert(IAssayRegistry.InvalidLabel.selector);
        r.initialize("Assay", resolver, router, address(vault));
    }

    function test_initialize_setsWiring() public view {
        assertEq(registry.parentLabel(), "assay");
        assertEq(registry.resolver(), resolver);
        assertEq(registry.router(), router);
        assertEq(address(registry.vault()), address(vault));
        assertTrue(registry.initialized());
        assertEq(registry.ethRegistry(), ethRegistry);
    }

    function test_register_beforeInitialize_reverts() public {
        AssayRegistry r = new AssayRegistry(ethRegistry);
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotInitialized.selector);
        r.register("bait", address(hook), _h(3000, 10, 10), address(0));
    }

    // ------------------------------------------------------------------
    // Registration and the namer rule (I-7, D-010)
    // ------------------------------------------------------------------

    function test_register_byOwnableOwner() public {
        vm.expectEmit(true, true, false, true, address(registry));
        emit IAssayRegistry.HookRegistered(address(hook), "bait", operator, address(hook).codehash);
        _register(address(hook), "bait");

        IAssayRegistry.HookRecord memory r = registry.record(address(hook));
        assertEq(r.label, "bait");
        assertEq(r.operator, operator);
        assertEq(r.codeHash, address(hook).codehash);
        assertEq(uint8(r.status), uint8(REGISTERED));
        assertEq(r.strikes, 0);
        assertEq(r.eta, 0);
        _assertHallmark(registry.activeHallmark(address(hook)), 3000, 10, 10, 1);
        assertEq(registry.hookOfLabel(keccak256("bait")), address(hook));
        assertEq(registry.operatorOf(address(hook)), operator);
    }

    function test_register_byContractNamer() public {
        ContractNamerHookStub h =
            ContractNamerHookStub(_deployStub("NamerStubs.sol:ContractNamerHookStub", "", SUPPORTED_STUB_FLAGS, 10));
        h.approve(operator);
        _register(address(h), "named");
        assertEq(registry.operatorOf(address(h)), operator);
    }

    function test_register_ownerRevertsFallsBackToContractNamer() public {
        RevertingOwnerHookStub h = RevertingOwnerHookStub(
            _deployStub("NamerStubs.sol:RevertingOwnerHookStub", abi.encode(operator), SUPPORTED_STUB_FLAGS, 11)
        );
        _register(address(h), "fallback");
        assertEq(registry.operatorOf(address(h)), operator);
    }

    function test_register_bySelf() public {
        SelfRegisteringHookStub h = SelfRegisteringHookStub(
            _deployStub("NamerStubs.sol:SelfRegisteringHookStub", "", SUPPORTED_STUB_FLAGS, 12)
        );
        h.registerSelf(registry, "selfie", _h(500, 0, 0));
        assertEq(registry.operatorOf(address(h)), address(h));
    }

    function test_register_rejectsNonNamer() public {
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotNamer.selector);
        registry.register("bait", address(hook), _h(3000, 10, 10), address(0));
    }

    function test_register_rejectsUnapprovedContractNamer() public {
        ContractNamerHookStub h =
            ContractNamerHookStub(_deployStub("NamerStubs.sol:ContractNamerHookStub", "", SUPPORTED_STUB_FLAGS, 10));
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotNamer.selector);
        registry.register("named", address(h), _h(3000, 10, 10), address(0));
    }

    function test_register_rejectsPlainContract() public {
        PlainHookStub h = PlainHookStub(_deployStub("NamerStubs.sol:PlainHookStub", "", SUPPORTED_STUB_FLAGS, 13));
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotNamer.selector);
        registry.register("plain", address(h), _h(3000, 10, 10), address(0));
    }

    function test_register_rejectsAddressWithoutCode() public {
        // Even the account itself cannot register an address without code as a hook.
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotNamer.selector);
        // An address with supported permission bits and no code (the permission check passes first, D-023).
        registry.register("eoa", _stubAddress(SUPPORTED_STUB_FLAGS, 15), _h(3000, 10, 10), address(0));
    }

    function test_register_rejectsDuplicateLabel() public {
        _register(address(hook), "bait");
        OwnableHookStub other = OwnableHookStub(_ownableStub(operator, 1));
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.LabelTaken.selector);
        registry.register("bait", address(other), _h(3000, 10, 10), address(0));
    }

    function test_register_rejectsDuplicateHook() public {
        _register(address(hook), "bait");
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.HookAlreadyRegistered.selector);
        registry.register("bait2", address(hook), _h(3000, 10, 10), address(0));
    }

    function test_register_labelRules() public {
        string[9] memory bad = [
            "",
            "Bait",
            "-bait",
            "bait-",
            "ba.it",
            "ba it",
            "ba_it",
            unicode"bä",
            "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" // 64 bytes
        ];
        for (uint256 i; i < bad.length; i++) {
            vm.prank(operator);
            vm.expectRevert(IAssayRegistry.InvalidLabel.selector);
            registry.register(bad[i], address(hook), _h(3000, 10, 10), address(0));
        }
        // 63 bytes, digits and inner hyphens are valid.
        bytes memory ok = new bytes(63);
        for (uint256 i; i < 63; i++) ok[i] = "a";
        ok[1] = "-";
        ok[2] = "0";
        ok[62] = "9";
        _register(address(hook), string(ok));
        assertEq(registry.hookOfLabel(keccak256(ok)), address(hook));
    }

    function test_register_rejectsInvalidHallmark() public {
        IAssayRegistry.Hallmark[3] memory bad =
            [_h(1_000_001, 0, 0), _h(0, 10_001, 0), _h(0, 0, 10_001)];
        for (uint256 i; i < bad.length; i++) {
            vm.prank(operator);
            vm.expectRevert(IAssayRegistry.InvalidHallmark.selector);
            registry.register("bait", address(hook), bad[i], address(0));
        }
        // Boundary values are valid.
        vm.prank(operator);
        registry.register("bait", address(hook), _h(1_000_000, 10_000, 10_000), address(0));
    }

    function test_register_ignoresSuppliedVersion() public {
        vm.prank(operator);
        registry.register("bait", address(hook), IAssayRegistry.Hallmark(3000, 1, 2, 999), address(0));
        _assertHallmark(registry.activeHallmark(address(hook)), 3000, 1, 2, 1);
    }

    function test_register_rejectsRecursiveRecordsResolver() public {
        vm.startPrank(operator);
        vm.expectRevert(IAssayRegistry.InvalidAddress.selector);
        registry.register("bait", address(hook), _h(3000, 10, 10), resolver);
        vm.expectRevert(IAssayRegistry.InvalidAddress.selector);
        registry.register("bait", address(hook), _h(3000, 10, 10), address(registry));
        registry.register("bait", address(hook), _h(3000, 10, 10), makeAddr("records"));
        vm.stopPrank();
        assertEq(registry.record(address(hook)).recordsResolver, makeAddr("records"));
    }

    function test_operatorIsFixed_afterHookOwnershipTransfer() public {
        _register(address(hook), "bait");
        vm.prank(operator);
        hook.transferOwnership(stranger);
        assertEq(registry.operatorOf(address(hook)), operator);
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.proposeHallmark(address(hook), _h(100, 0, 0));
        vm.prank(operator);
        registry.proposeHallmark(address(hook), _h(100, 0, 0));
    }

    // ------------------------------------------------------------------
    // Activation
    // ------------------------------------------------------------------

    function test_activate_requiresOperatorRegisteredAndBond() public {
        _register(address(hook), "bait");

        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.activate(address(hook));

        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotBonded.selector);
        registry.activate(address(hook));

        vault.setBonded(address(hook), true);
        vm.prank(operator);
        registry.activate(address(hook));
        _assertStatus(address(hook), ACTIVE);

        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, ACTIVE));
        registry.activate(address(hook));
    }

    function test_operatorFunctions_onUnregisteredHook_revert() public {
        vm.startPrank(operator);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.activate(address(hook));
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.proposeHallmark(address(hook), _h(1, 1, 1));
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.setRecordsResolver(address(hook), address(0));
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.reinstate(address(hook));
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.retire(address(hook));
        vm.stopPrank();
    }

    // ------------------------------------------------------------------
    // Hallmarks and timelock (I-8, D-016)
    // ------------------------------------------------------------------

    function test_hallmark_tighteningIsImmediate() public {
        _registerAndActivate(address(hook), "bait");
        vm.prank(operator);
        registry.proposeHallmark(address(hook), _h(500, 5, 10));
        _assertHallmark(registry.activeHallmark(address(hook)), 500, 5, 10, 2);
        (IAssayRegistry.Hallmark memory p, uint64 eta) = registry.pendingHallmark(address(hook));
        assertEq(eta, 0);
        assertEq(p.version, 0);
    }

    function test_hallmark_looseningWaitsForTimelock() public {
        _registerAndActivate(address(hook), "bait");
        uint64 expectedEta = uint64(T0) + registry.HALLMARK_TIMELOCK();
        vm.prank(operator);
        registry.proposeHallmark(address(hook), _h(10_000, 10, 10));

        _assertHallmark(registry.activeHallmark(address(hook)), 3000, 10, 10, 1);
        (IAssayRegistry.Hallmark memory p, uint64 eta) = registry.pendingHallmark(address(hook));
        assertEq(eta, expectedEta);
        _assertHallmark(p, 10_000, 10, 10, 2);

        vm.warp(expectedEta - 1);
        _assertHallmark(registry.activeHallmark(address(hook)), 3000, 10, 10, 1);
        (, IAssayRegistry.Hallmark memory g,,) = registry.guardView(address(hook));
        _assertHallmark(g, 3000, 10, 10, 1);

        vm.warp(expectedEta);
        _assertHallmark(registry.activeHallmark(address(hook)), 10_000, 10, 10, 2);
        (, g,,) = registry.guardView(address(hook));
        _assertHallmark(g, 10_000, 10, 10, 2);
        (, eta) = registry.pendingHallmark(address(hook));
        assertEq(eta, 0, "no pending after maturity");
    }

    function test_hallmark_mixedChangeIsLoosening() public {
        _registerAndActivate(address(hook), "bait");
        vm.prank(operator);
        registry.proposeHallmark(address(hook), _h(100, 11, 0)); // tighter fee, looser 0to1
        _assertHallmark(registry.activeHallmark(address(hook)), 3000, 10, 10, 1);
        (, uint64 eta) = registry.pendingHallmark(address(hook));
        assertGt(eta, 0);
    }

    function test_hallmark_tighteningCancelsPendingLoosening() public {
        _registerAndActivate(address(hook), "bait");
        vm.startPrank(operator);
        registry.proposeHallmark(address(hook), _h(10_000, 10, 10));
        registry.proposeHallmark(address(hook), _h(3000, 5, 5));
        vm.stopPrank();
        _assertHallmark(registry.activeHallmark(address(hook)), 3000, 5, 5, 3);
        vm.warp(T0 + 30 days);
        _assertHallmark(registry.activeHallmark(address(hook)), 3000, 5, 5, 3);
    }

    function test_hallmark_reproposedLooseningRestartsTimelock() public {
        _registerAndActivate(address(hook), "bait");
        uint256 t0 = T0;
        vm.prank(operator);
        registry.proposeHallmark(address(hook), _h(10_000, 10, 10));
        vm.warp(t0 + 1 days);
        vm.prank(operator);
        registry.proposeHallmark(address(hook), _h(20_000, 10, 10));
        (, uint64 eta) = registry.pendingHallmark(address(hook));
        assertEq(eta, t0 + 3 days);
        vm.warp(t0 + 2 days + 12 hours);
        _assertHallmark(registry.activeHallmark(address(hook)), 3000, 10, 10, 1);
        vm.warp(eta);
        _assertHallmark(registry.activeHallmark(address(hook)), 20_000, 10, 10, 3);
    }

    function test_hallmark_proposalAfterMaturityPromotesFirst() public {
        _registerAndActivate(address(hook), "bait");
        uint256 t0 = T0;
        vm.prank(operator);
        registry.proposeHallmark(address(hook), _h(10_000, 20, 20));
        vm.warp(t0 + 2 days);
        // Compared with the promoted (10_000, 20, 20), this is a tightening.
        vm.prank(operator);
        registry.proposeHallmark(address(hook), _h(9_000, 20, 20));
        _assertHallmark(registry.activeHallmark(address(hook)), 9_000, 20, 20, 3);
        IAssayRegistry.HookRecord memory r = registry.record(address(hook));
        assertEq(r.eta, 0);
    }

    function test_hallmark_onlyOperatorAndValidStatus() public {
        _register(address(hook), "bait");
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.proposeHallmark(address(hook), _h(1, 1, 1));

        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.InvalidHallmark.selector);
        registry.proposeHallmark(address(hook), _h(1_000_001, 1, 1));

        // Allowed while Registered.
        vm.prank(operator);
        registry.proposeHallmark(address(hook), _h(1, 1, 1));

        vm.prank(operator);
        registry.retire(address(hook));
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, REVOKED));
        registry.proposeHallmark(address(hook), _h(0, 0, 0));
    }

    /// I-8 and D-016 classification: the proposal is effective immediately iff it is at most as loose in every field.
    function testFuzz_hallmarkClassification(
        uint24 f0,
        uint16 a0,
        uint16 b0,
        uint24 f1,
        uint16 a1,
        uint16 b1,
        uint32 elapsed
    ) public {
        f0 = uint24(bound(f0, 0, 1_000_000));
        f1 = uint24(bound(f1, 0, 1_000_000));
        a0 = uint16(bound(a0, 0, 10_000));
        a1 = uint16(bound(a1, 0, 10_000));
        b0 = uint16(bound(b0, 0, 10_000));
        b1 = uint16(bound(b1, 0, 10_000));
        vm.prank(operator);
        registry.register("fuzz", address(hook), _h(f0, a0, b0), address(0));

        uint256 t0 = T0;
        vm.prank(operator);
        registry.proposeHallmark(address(hook), _h(f1, a1, b1));

        bool tightening = f1 <= f0 && a1 <= a0 && b1 <= b0;
        uint256 dt = uint256(elapsed) % (4 days);
        vm.warp(t0 + dt);
        IAssayRegistry.Hallmark memory eff = registry.activeHallmark(address(hook));
        bool matured = dt >= 2 days;
        if (tightening || matured) {
            _assertHallmark(eff, f1, a1, b1, 2);
        } else {
            _assertHallmark(eff, f0, a0, b0, 1);
        }
    }

    // ------------------------------------------------------------------
    // Records resolver
    // ------------------------------------------------------------------

    function test_setRecordsResolver() public {
        _register(address(hook), "bait");
        address r = makeAddr("records");
        vm.prank(operator);
        registry.setRecordsResolver(address(hook), r);
        assertEq(registry.record(address(hook)).recordsResolver, r);

        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.setRecordsResolver(address(hook), stranger);

        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.InvalidAddress.selector);
        registry.setRecordsResolver(address(hook), resolver);

        vm.prank(operator);
        registry.setRecordsResolver(address(hook), address(0));
        assertEq(registry.record(address(hook)).recordsResolver, address(0));
    }

    // ------------------------------------------------------------------
    // Violations and status machine (I-6)
    // ------------------------------------------------------------------

    function test_recordViolation_onlyRouter() public {
        _registerAndActivate(address(hook), "bait");
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotRouter.selector);
        registry.recordViolation(address(hook), reporter, bytes32("e"));
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotRouter.selector);
        registry.recordViolation(address(hook), reporter, bytes32("e"));
    }

    function test_recordViolation_suspendsAndFreezes() public {
        _registerAndActivate(address(hook), "bait");
        vm.expectEmit(true, true, false, true, address(registry));
        emit IAssayRegistry.ViolationRecorded(address(hook), reporter, bytes32("e"), 1);
        vm.prank(router);
        registry.recordViolation(address(hook), reporter, bytes32("e"));

        IAssayRegistry.HookRecord memory r = registry.record(address(hook));
        assertEq(uint8(r.status), uint8(SUSPENDED));
        assertEq(r.strikes, 1);
        assertEq(r.suspendedAt, T0);
        assertEq(vault.violationCalls(), 1);
        assertEq(vault.lastHook(), address(hook));
        assertEq(vault.lastReporter(), reporter);
    }

    function test_recordViolation_requiresActive() public {
        _register(address(hook), "bait");
        vm.prank(router);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, REGISTERED));
        registry.recordViolation(address(hook), reporter, bytes32("e"));

        vm.prank(router);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, NONE));
        registry.recordViolation(makeAddr("unknown"), reporter, bytes32("e"));
    }

    function test_recordViolation_vaultRevertBubbles() public {
        _registerAndActivate(address(hook), "bait");
        vault.setRevertOnViolation(true);
        vm.prank(router);
        vm.expectRevert("MockBondVault: forced revert");
        registry.recordViolation(address(hook), reporter, bytes32("e"));
        _assertStatus(address(hook), ACTIVE);
    }

    function test_reinstate_delayAndRebond() public {
        _registerAndActivate(address(hook), "bait");
        vm.prank(router);
        registry.recordViolation(address(hook), reporter, bytes32("e"));
        uint64 allowedAt = uint64(T0) + registry.REINSTATE_DELAY();

        vm.warp(allowedAt - 1);
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.ReinstateTooEarly.selector, allowedAt));
        registry.reinstate(address(hook));

        vm.warp(allowedAt);
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.reinstate(address(hook));

        vm.prank(operator);
        registry.reinstate(address(hook));
        _assertStatus(address(hook), REGISTERED);

        // The bond was frozen by the violation; activation needs a fresh bond.
        vm.prank(operator);
        vm.expectRevert(IAssayRegistry.NotBonded.selector);
        registry.activate(address(hook));
        vault.setBonded(address(hook), true);
        vm.prank(operator);
        registry.activate(address(hook));
        _assertStatus(address(hook), ACTIVE);
        assertEq(registry.record(address(hook)).strikes, 1, "strikes persist");
    }

    function test_reinstate_onlyFromSuspended() public {
        _registerAndActivate(address(hook), "bait");
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, ACTIVE));
        registry.reinstate(address(hook));
    }

    function test_thirdStrikeRevokes() public {
        _registerAndActivate(address(hook), "bait");
        uint256 t = T0;
        for (uint256 i = 1; i <= 3; i++) {
            if (i > 1) {
                t += 2 days;
                vm.warp(t);
                vm.prank(operator);
                registry.reinstate(address(hook));
                vault.setBonded(address(hook), true);
                vm.prank(operator);
                registry.activate(address(hook));
            }
            if (i == 3) {
                vm.expectEmit(true, false, false, false, address(registry));
                emit IAssayRegistry.HookRevoked(address(hook));
            }
            vm.prank(router);
            registry.recordViolation(address(hook), reporter, bytes32(i));
        }
        _assertStatus(address(hook), REVOKED);
        assertEq(registry.record(address(hook)).strikes, 3);
        assertEq(vault.violationCalls(), 3);

        vm.warp(T0 + 30 days);
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, REVOKED));
        registry.reinstate(address(hook));
    }

    function test_retire_fromRegisteredAndActive_only() public {
        _register(address(hook), "bait");
        vm.prank(operator);
        registry.retire(address(hook));
        _assertStatus(address(hook), REVOKED);

        OwnableHookStub h2 = OwnableHookStub(_ownableStub(operator, 2));
        _registerAndActivate(address(h2), "bait2");
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.retire(address(h2));
        vm.prank(operator);
        registry.retire(address(h2));
        _assertStatus(address(h2), REVOKED);

        OwnableHookStub h3 = OwnableHookStub(_ownableStub(operator, 3));
        _registerAndActivate(address(h3), "bait3");
        vm.prank(router);
        registry.recordViolation(address(h3), reporter, bytes32("e"));
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, SUSPENDED));
        registry.retire(address(h3));
    }

    function test_revoked_isTerminal_andLabelNeverReused() public {
        _registerAndActivate(address(hook), "bait");
        vm.prank(operator);
        registry.retire(address(hook));

        vm.startPrank(operator);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, REVOKED));
        registry.activate(address(hook));
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, REVOKED));
        registry.retire(address(hook));
        vm.expectRevert(IAssayRegistry.HookAlreadyRegistered.selector);
        registry.register("other", address(hook), _h(1, 1, 1), address(0));
        OwnableHookStub h2 = OwnableHookStub(_ownableStub(operator, 2));
        vm.expectRevert(IAssayRegistry.LabelTaken.selector);
        registry.register("bait", address(h2), _h(1, 1, 1), address(0));
        vm.stopPrank();

        vm.prank(router);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, REVOKED));
        registry.recordViolation(address(hook), reporter, bytes32("e"));
    }

    // ------------------------------------------------------------------
    // guardView and code hash (I-11)
    // ------------------------------------------------------------------

    function test_guardView_unregistered() public view {
        (IAssayRegistry.Status s, IAssayRegistry.Hallmark memory h, bool codeMatches, bool bonded) =
            registry.guardView(address(hook));
        assertEq(uint8(s), uint8(NONE));
        assertEq(h.version, 0);
        assertFalse(codeMatches);
        assertFalse(bonded);
    }

    function test_guardView_active() public {
        _registerAndActivate(address(hook), "bait");
        (IAssayRegistry.Status s, IAssayRegistry.Hallmark memory h, bool codeMatches, bool bonded) =
            registry.guardView(address(hook));
        assertEq(uint8(s), uint8(ACTIVE));
        _assertHallmark(h, 3000, 10, 10, 1);
        assertTrue(codeMatches);
        assertTrue(bonded);

        vault.setBonded(address(hook), false);
        (,,, bonded) = registry.guardView(address(hook));
        assertFalse(bonded);
    }

    function test_guardView_detectsCodeChange() public {
        _registerAndActivate(address(hook), "bait");
        vm.etch(address(hook), address(new PlainHookStub()).code);
        (,, bool codeMatches,) = registry.guardView(address(hook));
        assertFalse(codeMatches);
    }

    function test_guardView_gas() public {
        _registerAndActivate(address(hook), "bait");
        uint256 g = gasleft();
        registry.guardView(address(hook));
        g -= gasleft();
        emit log_named_uint("guardView gas (warm, includes vault.isBonded)", g);
        assertLt(g, 30_000);
    }

    // ------------------------------------------------------------------
    // ENSv2 registry behavior (I-12)
    // ------------------------------------------------------------------

    function test_getResolver_inEveryStatus() public {
        assertEq(registry.getResolver("bait"), address(0), "unbound");
        _register(address(hook), "bait");
        assertEq(registry.getResolver("bait"), resolver, "registered");
        vault.setBonded(address(hook), true);
        vm.prank(operator);
        registry.activate(address(hook));
        assertEq(registry.getResolver("bait"), resolver, "active");
        vm.prank(router);
        registry.recordViolation(address(hook), reporter, bytes32("e"));
        assertEq(registry.getResolver("bait"), resolver, "suspended");
        vm.warp(T0 + 2 days);
        vm.prank(operator);
        registry.reinstate(address(hook));
        vm.prank(operator);
        registry.retire(address(hook));
        assertEq(registry.getResolver("bait"), resolver, "revoked");
        assertEq(registry.getResolver("bai"), address(0), "other label");
    }

    function test_subregistryAndParent() public view {
        assertEq(registry.getSubregistry("bait"), address(0));
        (address parent, string memory label) = registry.getParent();
        assertEq(parent, ethRegistry);
        assertEq(label, "assay");
    }

    function test_supportsInterface() public view {
        assertTrue(registry.supportsInterface(0x01ffc9a7));
        assertTrue(registry.supportsInterface(type(IENSv2Registry).interfaceId));
        assertTrue(registry.supportsInterface(0x4e2312e0));
        assertFalse(registry.supportsInterface(0xffffffff));
    }

    function test_erc1155_acceptsOnlyFromEthRegistry() public {
        vm.prank(ethRegistry);
        assertEq(registry.onERC1155Received(address(0), address(0), 1, 1, ""), registry.onERC1155Received.selector);
        vm.prank(ethRegistry);
        assertEq(
            registry.onERC1155BatchReceived(address(0), address(0), new uint256[](0), new uint256[](0), ""),
            registry.onERC1155BatchReceived.selector
        );
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotParentRegistry.selector);
        registry.onERC1155Received(address(0), address(0), 1, 1, "");
        vm.prank(stranger);
        vm.expectRevert(IAssayRegistry.NotParentRegistry.selector);
        registry.onERC1155BatchReceived(address(0), address(0), new uint256[](0), new uint256[](0), "");
    }

    function test_isNamer_variants() public {
        assertTrue(registry.isNamer(operator, operator), "self");
        assertTrue(registry.isNamer(address(hook), operator), "ownable");
        assertFalse(registry.isNamer(address(hook), stranger), "ownable stranger");
        assertFalse(registry.isNamer(stranger, operator), "eoa other");
        PlainHookStub plain = PlainHookStub(_deployStub("NamerStubs.sol:PlainHookStub", "", SUPPORTED_STUB_FLAGS, 14));
        assertFalse(registry.isNamer(address(plain), operator), "plain");
    }
}
