// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IBondVault} from "../../src/interfaces/IBondVault.sol";
import {HookStubDeployer} from "../utils/HookStubDeployer.sol";
import {ContractNamerHookStub, SelfRegisteringHookStub} from "../utils/NamerStubs.sol";

/// @title Hook permission scope at registration (D-023, M2.6 finding N-01)
/// @notice Real registry and real vault. A hook address carrying beforeSwapReturnDelta (bit 3),
///         afterAddLiquidityReturnDelta (bit 1) or afterRemoveLiquidityReturnDelta (bit 0) must never get a record,
///         an operator, a bond, an Active status or a recordable violation. Every other permission set registers.
contract AssayRegistryHookScopeTest is HookStubDeployer {
    uint256 internal constant T0 = 1_800_000_000;
    uint160 internal constant B3 = Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG;
    uint160 internal constant B1 = Hooks.AFTER_ADD_LIQUIDITY_RETURNS_DELTA_FLAG;
    uint160 internal constant B0 = Hooks.AFTER_REMOVE_LIQUIDITY_RETURNS_DELTA_FLAG;
    uint160 internal constant REJECTED = B3 | B1 | B0;

    AssayRegistry internal registry;
    BondVault internal vault;
    address internal router = makeAddr("router");
    address internal operator = makeAddr("operator");
    address internal reporter = makeAddr("reporter");

    function setUp() public {
        vm.warp(T0);
        registry = new AssayRegistry(makeAddr("ethRegistry"));
        vault = new BondVault(registry, 0.05 ether);
        registry.initialize("assay", makeAddr("resolver"), router, address(vault));
        vm.deal(operator, 100 ether);
    }

    function _h() internal pure returns (IAssayRegistry.Hallmark memory) {
        return IAssayRegistry.Hallmark(3000, 10, 10, 0);
    }

    function _unsupported(uint160 rejected) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(IAssayRegistry.UnsupportedHookPermissions.selector, rejected);
    }

    /// Attempts registration of an Ownable stub at an address with exactly `flags`; returns the hook address.
    function _try(uint160 flags, uint256 salt, string memory label)
        internal
        returns (address h, bool ok, bytes memory err)
    {
        h = _deployStub("NamerStubs.sol:OwnableHookStub", abi.encode(operator), flags, salt);
        vm.prank(operator);
        try registry.register(label, h, _h(), address(0)) {
            ok = true;
        } catch (bytes memory e) {
            err = e;
        }
    }

    /// A rejected hook is in no lifecycle state, and no lifecycle entry point accepts it.
    function _assertOutsideLifecycle(address h, string memory label) internal {
        assertEq(uint8(registry.statusOf(h)), uint8(IAssayRegistry.Status.None), "status");
        assertEq(registry.operatorOf(h), address(0), "operator");
        assertEq(registry.hookOfLabel(keccak256(bytes(label))), address(0), "label bound");
        assertEq(registry.record(h).codeHash, bytes32(0), "code hash pinned");
        (IAssayRegistry.Status s,,, bool bonded) = registry.guardView(h);
        assertEq(uint8(s), uint8(IAssayRegistry.Status.None));
        assertFalse(bonded);

        // Bond: neither the would-be operator nor the hook itself is an operator.
        vm.prank(operator);
        vm.expectRevert(IBondVault.NotOperator.selector);
        vault.bond{value: 1 ether}(h);
        vm.deal(h, 1 ether);
        vm.prank(h);
        vm.expectRevert(IBondVault.NotOperator.selector);
        vault.bond{value: 1 ether}(h);
        assertEq(vault.bondOf(h).amount, 0);

        // Registry lifecycle.
        vm.startPrank(operator);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.activate(h);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.proposeHallmark(h, _h());
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.reinstate(h);
        vm.expectRevert(IAssayRegistry.NotOperator.selector);
        registry.retire(h);
        vm.stopPrank();

        // Slashing: the router cannot record against it, and the vault only listens to the registry.
        vm.prank(router);
        vm.expectRevert(abi.encodeWithSelector(IAssayRegistry.InvalidStatus.selector, IAssayRegistry.Status.None));
        registry.recordViolation(h, reporter, bytes32("e"));
        vm.prank(router);
        vm.expectRevert(IBondVault.NotRegistry.selector);
        vault.onViolation(h, reporter);
    }

    function test_rejectedSetPinsTheV4Definitions() public view {
        assertEq(B3, uint160(1) << 3);
        assertEq(B1, uint160(1) << 1);
        assertEq(B0, uint160(1));
        assertEq(registry.REJECTED_HOOK_FLAGS(), REJECTED);
    }

    function test_eachRejectedBitAlone_andWithItsParentFlag() public {
        uint160[3] memory bits = [B3, B1, B0];
        uint160[3] memory parents =
            [Hooks.BEFORE_SWAP_FLAG, Hooks.AFTER_ADD_LIQUIDITY_FLAG, Hooks.AFTER_REMOVE_LIQUIDITY_FLAG];
        for (uint256 i; i < 3; i++) {
            for (uint256 withParent; withParent < 2; withParent++) {
                uint160 flags = bits[i] | (withParent == 1 ? parents[i] : 0);
                string memory label = string(abi.encodePacked("r", vm.toString(i), vm.toString(withParent)));
                (address h, bool ok, bytes memory err) = _try(flags, 100 + i * 2 + withParent, label);
                assertFalse(ok);
                assertEq(err, _unsupported(bits[i]));
                _assertOutsideLifecycle(h, label);
            }
        }
    }

    /// Every non-empty subset of the rejected bits, combined with representative supported permission sets
    /// (none, every supported bit, a fee-adjustment hook, a dynamic-fee hook, a valid v4 custom curve).
    function test_everyRejectedCombination_withSupportedSets() public {
        uint160 allSupported = Hooks.ALL_HOOK_MASK & ~REJECTED;
        uint160[5] memory supported = [
            uint160(0),
            allSupported,
            Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG,
            Hooks.BEFORE_SWAP_FLAG,
            Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG
        ];
        uint256 salt = 1000;
        for (uint256 subset = 1; subset < 8; subset++) {
            uint160 rej = (subset & 4 != 0 ? B3 : 0) | (subset & 2 != 0 ? B1 : 0) | (subset & 1 != 0 ? B0 : 0);
            for (uint256 j; j < supported.length; j++) {
                string memory label = string(abi.encodePacked("c", vm.toString(subset), vm.toString(j)));
                (address h, bool ok, bytes memory err) = _try(rej | supported[j], salt++, label);
                assertFalse(ok, "rejected combination registered");
                assertEq(err, _unsupported(rej), "rejectedFlags must be exactly the offending bits");
                assertEq(uint8(registry.statusOf(h)), uint8(IAssayRegistry.Status.None));
            }
        }
    }

    /// Over all 2^14 permission sets: registration succeeds exactly when no rejected bit is set, and a rejection
    /// reports exactly the offending bits and writes nothing.
    /// forge-config: default.fuzz.runs = 1000
    /// forge-config: deep.fuzz.runs = 10000
    function testFuzz_registerIffNoRejectedBit(uint16 flagSeed, uint256 salt) public {
        uint160 flags = uint160(flagSeed) & Hooks.ALL_HOOK_MASK;
        (address h, bool ok, bytes memory err) = _try(flags, salt, "fuzz");
        if (flags & REJECTED == 0) {
            assertTrue(ok, "supported permission set refused");
            assertEq(uint8(registry.statusOf(h)), uint8(IAssayRegistry.Status.Registered));
        } else {
            assertFalse(ok);
            assertEq(err, _unsupported(flags & REJECTED));
            assertEq(registry.hookOfLabel(keccak256("fuzz")), address(0));
            assertEq(registry.operatorOf(h), address(0));
        }
    }

    /// The check does not depend on who registers: the hook itself and an approved contract namer are refused too.
    function test_everyNamerPathIsRefused() public {
        uint160 flags = Hooks.BEFORE_SWAP_FLAG | B3;

        SelfRegisteringHookStub self_ =
            SelfRegisteringHookStub(_deployStub("NamerStubs.sol:SelfRegisteringHookStub", "", flags, 201));
        vm.expectRevert(_unsupported(B3));
        self_.registerSelf(registry, "self", _h());

        ContractNamerHookStub cn =
            ContractNamerHookStub(_deployStub("NamerStubs.sol:ContractNamerHookStub", "", flags, 202));
        cn.approve(operator);
        vm.prank(operator);
        vm.expectRevert(_unsupported(B3));
        registry.register("namer", address(cn), _h(), address(0));

        _assertOutsideLifecycle(address(self_), "self");
        _assertOutsideLifecycle(address(cn), "namer");
    }

    /// A rejected attempt leaves the label free and blocks nothing: a supported hook can take the same label, and the
    /// rejected hook stays rejected on every later attempt.
    function test_rejectionWritesNothing_labelStaysFree() public {
        (address bad,,) = _try(Hooks.BEFORE_SWAP_FLAG | B3, 301, "shared");
        (address good, bool ok,) = _try(Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG, 302, "shared");
        assertTrue(ok);
        assertEq(registry.hookOfLabel(keccak256("shared")), good);
        vm.prank(operator);
        vm.expectRevert(_unsupported(B3));
        registry.register("other", bad, _h(), address(0));
        _assertOutsideLifecycle(bad, "other");
    }

    /// A supported fee-adjustment hook (decision A) and a beforeSwap hook (decision B) keep the full lifecycle:
    /// register, bond, activate, violation, settle, reinstate, re-bond, activate.
    function test_supportedHooks_fullLifecycleUnchanged() public {
        uint160[2] memory sets = [
            Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG, Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG
        ];
        for (uint256 i; i < 2; i++) {
            string memory label = string(abi.encodePacked("ok", vm.toString(i)));
            (address h, bool ok,) = _try(sets[i], 400 + i, label);
            assertTrue(ok);
            vm.startPrank(operator);
            vault.bond{value: 1 ether}(h);
            registry.activate(h);
            vm.stopPrank();
            vm.prank(router);
            registry.recordViolation(h, reporter, bytes32("e"));
            assertEq(uint8(registry.statusOf(h)), uint8(IAssayRegistry.Status.Suspended));
            assertGt(vault.bondOf(h).frozenAt, 0);
            vm.warp(T0 + 2 days);
            vault.settle(h);
            vm.startPrank(operator);
            registry.reinstate(h);
            vault.bond{value: 1 ether}(h);
            registry.activate(h);
            vm.stopPrank();
            assertEq(uint8(registry.statusOf(h)), uint8(IAssayRegistry.Status.Active));
            vm.warp(T0);
        }
    }
}
