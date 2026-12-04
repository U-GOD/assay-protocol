// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {SwapParams} from "v4-core/src/types/PoolOperation.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {RouterTestBase} from "./RouterTestBase.sol";
import {BaitHook} from "../fixtures/hooks/BaitHook.sol";
import {SwapExecutor} from "../utils/SwapExecutor.sol";

/// @title AssayRouter properties at the envelope boundary (invariants I-3, I-4)
/// @notice A hook that takes `fee` bps of the unspecified amount on a pool whose LP fee equals the declared maximum.
///         The hook-free baseline B is bit-exact, so the outcome is predictable to the wei:
///         - exact input:  actual = B - floor(B * fee / 1e4); violation iff actual < floor(B * (1e4 - bps) / 1e4)
///         - exact output: actual = B + floor(B * fee / 1e4); violation iff actual > ceil(B * (1e4 + bps) / 1e4)
///         The fuzz requires the router's outcome to match the prediction exactly, and, on a violation, requires
///         that no balance moved.
contract AssayRouterInvariantTest is RouterTestBase {
    BaitHook internal hook;
    PoolKey internal k;
    SwapExecutor internal executor;

    function setUp() public override {
        super.setUp();
        hook = BaitHook(
            _deployHook(
                "BaitHook.sol:BaitHook",
                abi.encode(manager),
                Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG,
                0xB2
            )
        );
        k = _pool(address(hook), 3000);
        executor = new SwapExecutor(manager);
        _fund(address(executor), 1e30);
    }

    function testFuzz_outcomeMatchesEnvelopeExactly(uint16 feeBps, uint16 declaredBps, bool zeroForOne, uint96 rawAmount, bool exactOut)
        public
    {
        feeBps = uint16(bound(feeBps, 0, 200));
        declaredBps = uint16(bound(declaredBps, 0, 200));
        uint256 amount = bound(rawAmount, 1e9, 5e19);
        int256 amountSpecified = exactOut ? int256(amount) : -int256(amount);

        vm.prank(address(hook));
        registry.register("bait", address(hook), IAssayRegistry.Hallmark(3000, declaredBps, declaredBps, 0), address(0));
        vault.setBonded(address(hook), true);
        vm.prank(address(hook));
        registry.activate(address(hook));

        // Baseline B: the same swap with the hook taking nothing (the pool's LP fee equals the declared maximum).
        uint256 snap = vm.snapshotState();
        hook.setFeeBps(0);
        IAssayRouter.GuardedSwap memory p = _params(k, zeroForOne, amountSpecified);
        BalanceDelta d = executor.exec(k, SwapParams(zeroForOne, amountSpecified, p.sqrtPriceLimitX96));
        vm.revertToState(snap);
        bool specifiedIs0 = zeroForOne == !exactOut;
        int128 unspec = specifiedIs0 ? d.amount1() : d.amount0();
        uint256 b = unspec < 0 ? uint256(uint128(-unspec)) : uint256(uint128(unspec));

        uint256 fee = b * feeBps / 10_000;
        bool expectViolation = exactOut
            ? b + fee > (b * (10_000 + uint256(declaredBps)) + 9_999) / 10_000
            : b - fee < b * (10_000 - uint256(declaredBps)) / 10_000;

        hook.setFeeBps(feeBps);
        uint256 t0 = _bal(currency0, trader);
        uint256 t1 = _bal(currency1, trader);
        (IAssayRouter.Outcome outcome, uint256 amountIn, uint256 amountOut) = _swap(p);

        if (expectViolation) {
            assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.ViolationRecorded), "expected violation");
            assertEq(_bal(currency0, trader), t0, "trader currency0 moved");
            assertEq(_bal(currency1, trader), t1, "trader currency1 moved");
            assertEq(uint8(registry.statusOf(address(hook))), uint8(IAssayRegistry.Status.Suspended));
        } else {
            assertEq(uint8(outcome), uint8(IAssayRouter.Outcome.Executed), "expected execution");
            if (exactOut) {
                assertEq(amountOut, amount);
                assertEq(amountIn, b + fee);
            } else {
                assertEq(amountIn, amount);
                assertEq(amountOut, b - fee);
            }
            assertEq(uint8(registry.statusOf(address(hook))), uint8(IAssayRegistry.Status.Active));
        }
        assertEq(_bal(currency0, address(router)), 0);
        assertEq(_bal(currency1, address(router)), 0);
    }
}
