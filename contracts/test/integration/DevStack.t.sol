// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {DevStack} from "../../script/DevStack.s.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";

/// @notice Exposes DevStack's internal steps without broadcasting. The harness is deployer, operator and trader.
contract DevStackHarness is DevStack {
    function deploy() external returns (Stack memory) {
        return _deployStack(address(this));
    }

    function runDemo(Stack memory s) external returns (IAssayRouter.Outcome, IAssayRouter.Outcome) {
        return _demo(s, address(this));
    }

    receive() external payable {}
}

/// @title DevStack (frontend milestone F2)
/// @notice The local stack's own deployment and demonstration steps, run on a fresh PoolManager: both hooks are
///         active and guardable, a swap through `steady` executes, and a swap through `bait` at 75 bp records a
///         violation (hook suspended, bond frozen). The CREATE2 factory is placed at its Anvil address first.
contract DevStackTest is Test {
    bytes internal constant FACTORY_CODE =
        hex"7fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffe03601600081602082378035828234f58015156039578182fd5b8082525050506014600cf3";

    DevStackHarness internal harness;

    function setUp() public {
        if (CREATE2_FACTORY.code.length == 0) vm.etch(CREATE2_FACTORY, FACTORY_CODE);
        harness = new DevStackHarness();
        vm.deal(address(harness), 10 ether);
    }

    function test_stackIsLiveAndDemoProducesBothOutcomes() public {
        DevStack.Stack memory s = harness.deploy();
        AssayRegistry registry = AssayRegistry(s.registry);

        uint160 flags = Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;
        assertEq(uint160(s.steady) & Hooks.ALL_HOOK_MASK, flags, "steady permission bits");
        assertEq(uint160(s.bait) & Hooks.ALL_HOOK_MASK, flags, "bait permission bits");
        assertEq(uint8(registry.statusOf(s.steady)), uint8(IAssayRegistry.Status.Active));
        assertEq(uint8(registry.statusOf(s.bait)), uint8(IAssayRegistry.Status.Active));
        assertEq(registry.operatorOf(s.bait), address(harness));
        assertTrue(BondVault(payable(s.vault)).isBonded(s.bait));

        (IAssayRouter.Outcome a, IAssayRouter.Outcome b) = harness.runDemo(s);
        assertEq(uint8(a), uint8(IAssayRouter.Outcome.Executed), "steady swap executes");
        assertEq(uint8(b), uint8(IAssayRouter.Outcome.ViolationRecorded), "bait swap records a violation");
        assertEq(uint8(registry.statusOf(s.bait)), uint8(IAssayRegistry.Status.Suspended), "bait suspended");
        assertEq(uint8(registry.statusOf(s.steady)), uint8(IAssayRegistry.Status.Active), "steady unaffected");
        assertFalse(BondVault(payable(s.vault)).isBonded(s.bait), "bait bond frozen");
    }
}
