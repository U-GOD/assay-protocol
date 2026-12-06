// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {IHooks} from "v4-core/src/interfaces/IHooks.sol";
import {TickMath} from "v4-core/src/libraries/TickMath.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {BalanceDelta, toBalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {Deploy, AssayDeployment} from "../../script/Deploy.s.sol";
import {SepoliaDemo} from "../../script/SepoliaDemo.s.sol";
import {AssayDemoHook} from "../../script/demo/AssayDemoHook.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {AssayRouter} from "../../src/router/AssayRouter.sol";
import {BondVault} from "../../src/vault/BondVault.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";

/// @title Sepolia demonstration stack on a Sepolia fork (M4.4)
/// @notice Deploys the protocol with `Deploy`'s own phases, then runs `SepoliaDemo` against it, inside the fork:
///         nothing is broadcast. Checks that the stack is usable (both hooks active and bonded, an honest swap
///         executes, a raised fee records a violation), that a second run changes nothing, and that the demo hook
///         cannot be driven by anyone but its owner and the PoolManager.
/// @dev Needs SEPOLIA_RPC_URL; skipped otherwise. Block: SEPOLIA_FORK_BLOCK, default 12265490. Manifests go to
///      `deployments/dry-run/`, which git ignores.
contract SepoliaDemoForkTest is Test {
    Deploy internal deploy;
    SepoliaDemo internal demo;
    address internal deployer = makeAddr("deployer");
    address internal operator = makeAddr("operator");
    address internal trader = makeAddr("trader");
    string internal constant PROTOCOL = "deployments/dry-run/demo-protocol.json";
    string internal constant DEMO = "deployments/dry-run/demo-stack.json";
    AssayDeployment.Plan internal p;
    SepoliaDemo.Config internal c;

    function setUp() public {
        string memory rpc = vm.envOr("SEPOLIA_RPC_URL", string(""));
        if (bytes(rpc).length == 0) {
            vm.skip(true);
            return;
        }
        vm.createSelectFork(rpc, vm.envOr("SEPOLIA_FORK_BLOCK", uint256(12_265_490)));
        deploy = new Deploy();
        AssayDeployment.Config memory dc;
        dc.deployer = deployer;
        dc.parentLabel = _freeLabel();
        dc.parentDuration = 365 days;
        dc.secret = keccak256("m4.4 demo dry run secret");
        dc.minBond = 0.05 ether;
        p = deploy.commitWith(dc, PROTOCOL);
        vm.warp(block.timestamp + 61);
        deploy.deployAndRegisterWith(dc, PROTOCOL);

        demo = new SepoliaDemo();
        c.operator = operator;
        c.bond = 0.05 ether;
        c.traders = new address[](1);
        c.traders[0] = trader;
        c.steadyLabel = "steady";
        c.baitLabel = "bait";
        vm.deal(operator, 0.1 ether);
    }

    function test_stack_usableAndResumable() public {
        SepoliaDemo.Demo memory d = demo.runWith(c, PROTOCOL, DEMO);
        AssayRegistry registry = AssayRegistry(p.registry);
        BondVault vault = BondVault(payable(p.vault));
        for (uint256 i; i < 2; i++) {
            address hook = i == 0 ? d.steady : d.bait;
            assertEq(uint8(registry.statusOf(hook)), uint8(IAssayRegistry.Status.Active));
            assertEq(registry.operatorOf(hook), operator);
            assertTrue(vault.isBonded(hook));
            assertEq(AssayDemoHook(hook).owner(), operator);
        }
        assertEq(operator.balance, 0, "exactly two minimum bonds");
        assertEq(MockERC20(d.token0).balanceOf(trader), 10_000e18);
        assertLt(uint160(d.token0), uint160(d.token1));
        string memory j = vm.readFile(DEMO);
        assertEq(vm.parseJsonAddress(j, ".hooks.steady.address"), d.steady);
        assertEq(
            vm.parseJsonUint(j, ".protocolDeploymentBlock"), vm.parseJsonUint(vm.readFile(PROTOCOL), ".deploymentBlock")
        );

        // A second run finds everything in place and sends nothing that changes state (no second bond).
        vm.deal(operator, 1 ether);
        SepoliaDemo.Demo memory again = demo.runWith(c, PROTOCOL, DEMO);
        assertEq(again.steady, d.steady);
        assertEq(again.token0, d.token0);
        assertEq(operator.balance, 1 ether);
        assertEq(vault.bondOf(d.steady).amount, 0.05 ether);

        // Honest swap through steady (10 bp, inside the 30 bp hallmark): executes.
        vm.startPrank(trader);
        MockERC20(d.token0).approve(p.router, type(uint256).max);
        (IAssayRouter.Outcome a,,,) = AssayRouter(p.router).swap(_swap(d, d.steady));
        vm.stopPrank();
        assertEq(uint8(a), uint8(IAssayRouter.Outcome.Executed));

        // The owner raises bait to 75 bp: the next guarded swap records a violation and suspends it.
        vm.prank(operator);
        AssayDemoHook(d.bait).setFeeBps(75);
        vm.prank(trader);
        (IAssayRouter.Outcome b,,,) = AssayRouter(p.router).swap(_swap(d, d.bait));
        assertEq(uint8(b), uint8(IAssayRouter.Outcome.ViolationRecorded));
        assertEq(uint8(registry.statusOf(d.bait)), uint8(IAssayRegistry.Status.Suspended));
        assertFalse(vault.isBonded(d.bait));

        // A run after the violation still succeeds and does not try to bond the suspended hook again.
        demo.runWith(c, PROTOCOL, DEMO);
        assertEq(operator.balance, 1 ether);

        // A second violation demonstration: a new bait hook (salt search starts past the first) under a new label.
        // Only the new hook is created and bonded; steady, the tokens and the pools are reused.
        c.baitLabel = "bait2";
        c.baitSaltStart = uint256(d.baitSalt) + 1;
        SepoliaDemo.Demo memory second = demo.runWith(c, PROTOCOL, DEMO);
        assertTrue(second.bait != d.bait);
        assertEq(second.steady, d.steady);
        assertEq(uint8(registry.statusOf(second.bait)), uint8(IAssayRegistry.Status.Active));
        assertEq(uint8(registry.statusOf(d.bait)), uint8(IAssayRegistry.Status.Suspended));
        assertEq(operator.balance, 0.95 ether, "one more bond");
    }

    function test_hook_onlyOwnerAndPoolManager() public {
        SepoliaDemo.Demo memory d = demo.runWith(c, PROTOCOL, DEMO);
        AssayDemoHook hook = AssayDemoHook(d.steady);
        vm.expectRevert(AssayDemoHook.NotOwner.selector);
        hook.setFeeBps(75);
        vm.expectRevert(AssayDemoHook.NotOwner.selector);
        hook.withdraw(Currency.wrap(d.token0), address(this), 1);
        vm.prank(operator);
        vm.expectRevert(abi.encodeWithSelector(AssayDemoHook.FeeTooHigh.selector, 501));
        hook.setFeeBps(501);
        PoolKey memory key = PoolKey(Currency.wrap(d.token0), Currency.wrap(d.token1), 3000, 60, IHooks(d.steady));
        vm.expectRevert(AssayDemoHook.NotPoolManager.selector);
        hook.afterSwap(address(this), key, SwapParams(true, -1e18, 0), toBalanceDelta(-1e18, 1e18), "");
    }

    function test_refusesTakenLabel() public {
        // Someone else's hook already holds "steady": the run stops before signing anything.
        SepoliaDemo.Demo memory d = demo.plan(c, _protocol());
        c.steadyLabel = "taken";
        c.baitLabel = "bait2";
        demo.runWith(c, PROTOCOL, DEMO);
        c.steadyLabel = "steady";
        c.baitLabel = "taken";
        c.operator = trader; // a different operator plans different hooks
        vm.deal(trader, 0.1 ether);
        vm.expectRevert(abi.encodeWithSelector(SepoliaDemo.LabelTaken.selector, "taken", d.steady));
        demo.runWith(c, PROTOCOL, DEMO);
    }

    function _protocol() internal view returns (SepoliaDemo.Protocol memory r) {
        r.poolManager = AssayDeployment.POOL_MANAGER;
        r.registry = p.registry;
        r.vault = p.vault;
        r.router = p.router;
    }

    function _swap(SepoliaDemo.Demo memory d, address hook) internal view returns (IAssayRouter.GuardedSwap memory) {
        return IAssayRouter.GuardedSwap({
            key: PoolKey(Currency.wrap(d.token0), Currency.wrap(d.token1), 3000, 60, IHooks(hook)),
            zeroForOne: true,
            amountSpecified: -1e18,
            sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1,
            limitAmount: 0,
            recipient: trader,
            deadline: block.timestamp + 1 hours,
            hookData: "",
            reporter: address(0)
        });
    }

    function _freeLabel() internal view returns (string memory l) {
        for (uint256 i; i < 50; i++) {
            l = string.concat("assaym4demo", vm.toString(i));
            (bool ok, bytes memory ret) =
                AssayDeployment.ETH_REGISTRAR.staticcall(abi.encodeWithSignature("isAvailable(string)", l));
            if (ok && abi.decode(ret, (bool))) return l;
        }
        revert("no free label");
    }
}
