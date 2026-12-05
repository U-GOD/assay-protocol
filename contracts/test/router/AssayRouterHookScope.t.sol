// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {ModifyLiquidityParams} from "v4-core/src/types/PoolOperation.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {IAssayRouter} from "../../src/interfaces/IAssayRouter.sol";
import {RouterTestBase} from "./RouterTestBase.sol";
import {BaitHook} from "../fixtures/hooks/BaitHook.sol";
import {CustomCurveHook} from "../fixtures/hooks/CustomCurveHook.sol";

/// @title Hook permission scope seen from the router (D-023, M2.6 finding N-01)
/// @notice Real registry (mock vault). Shows that the registry boundary cannot be bypassed by placing custom-curve
///         code at an address without bit 3, and that supported fee-adjustment hooks (decision A) cannot be framed by
///         third-party liquidity when their take is capped at the declared maxExtraBps.
contract AssayRouterHookScopeTest is RouterTestBase {
    uint160 internal constant BEFORE = Hooks.BEFORE_SWAP_FLAG;
    uint160 internal constant AFTER_DELTA = Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;

    address internal attacker = makeAddr("attacker");

    /// Bypass attempt: the custom-curve code is deployed at an address carrying beforeSwap only, so it registers.
    /// The PoolManager ignores its returned delta (no bit 3) and swaps the trader's full amount through the pool; the
    /// hook's own take and payment stay unsettled, so the whole transaction reverts. Even at a poor rate, nothing is
    /// recorded and nobody's balance changes.
    function test_customCurveCodeWithoutBit3_cannotReplacePoolPricing() public {
        CustomCurveHook h =
            CustomCurveHook(_deployHook("CustomCurveHook.sol:CustomCurveHook", abi.encode(manager), BEFORE, 0x5C1));
        _fund(address(h), 1e30);
        h.setRate(1, 2); // would be a violation if it could price the swap
        PoolKey memory k = _pool(address(h), 3000);
        _activate(address(h), "curve-no-bit3", _hallmark(3000, 10));

        uint256 t0 = _bal(currency0, trader);
        uint256 r1 = _bal(currency1, recipient);
        vm.prank(trader);
        (bool ok,) = address(router).call(abi.encodeCall(router.swap, (_params(k, true, -1e18))));
        assertFalse(ok, "unsettled hook deltas revert the unlock");
        assertEq(vault.violationCalls(), 0);
        assertEq(uint8(registry.statusOf(address(h))), uint8(IAssayRegistry.Status.Active));
        assertEq(_bal(currency0, trader), t0);
        assertEq(_bal(currency1, recipient), r1);
    }

    /// Decision A: a fee-adjustment hook whose afterSwap take is at most maxExtraBps of the pool's own delta is never
    /// recorded, whatever liquidity a third party adds (range, size), in either direction and swap mode.
    /// forge-config: default.fuzz.runs = 512
    /// forge-config: deep.fuzz.runs = 5000
    function testFuzz_cappedAfterSwapTake_neverFramedByLiquidity(
        uint16 bpsSeed,
        int24 lowerSeed,
        int24 upperSeed,
        uint128 liquidity,
        uint96 amount,
        bool zeroForOne,
        bool exactOut
    ) public {
        BaitHook h = BaitHook(_deployHook("BaitHook.sol:BaitHook", abi.encode(manager), AFTER_DELTA, 0x5C3));
        uint16 bps = uint16(bound(bpsSeed, 0, 500));
        h.setFeeBps(bound(bpsSeed >> 1, 0, bps)); // take never above the declared cap
        PoolKey memory k = _pool(address(h), 3000);
        _activate(address(h), "capped", _hallmark(3000, bps));

        int24 lo = (int24(bound(lowerSeed, -60_000, 59_940)) / 60) * 60;
        int24 hi = (int24(bound(upperSeed, int256(lo) + 60, 60_000)) / 60) * 60;
        if (hi <= lo) hi = lo + 60;
        liquidity = uint128(bound(liquidity, 1e18, 1e27));
        modifyLiquidityRouter.modifyLiquidity(
            k, ModifyLiquidityParams(lo, hi, int256(uint256(liquidity)), bytes32("3p")), ""
        );

        int256 amt = int256(bound(amount, 1e9, 1e20));
        IAssayRouter.GuardedSwap memory p = _params(k, zeroForOne, exactOut ? amt : -amt);
        vm.prank(trader);
        (bool ok, bytes memory ret) = address(router).call(abi.encodeCall(router.swap, (p)));
        if (ok) {
            (IAssayRouter.Outcome o,,,) = abi.decode(ret, (IAssayRouter.Outcome, uint256, uint256, uint256));
            assertEq(uint8(o), uint8(IAssayRouter.Outcome.Executed), "capped fee hook framed");
        }
        assertEq(vault.violationCalls(), 0);
    }

    /// Control for the fuzz above: the same hook taking one basis point more than it declares is recorded, so the
    /// fuzz is not vacuous.
    function test_control_uncappedTakeIsRecorded() public {
        BaitHook h = BaitHook(_deployHook("BaitHook.sol:BaitHook", abi.encode(manager), AFTER_DELTA, 0x5C4));
        h.setFeeBps(11);
        PoolKey memory k = _pool(address(h), 3000);
        _activate(address(h), "uncapped", _hallmark(3000, 10));
        (IAssayRouter.Outcome o,,) = _swap(_params(k, true, -1e18));
        assertEq(uint8(o), uint8(IAssayRouter.Outcome.ViolationRecorded));
    }
}
