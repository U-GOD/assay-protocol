// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Deployers} from "v4-core/test/utils/Deployers.sol";
import {CurveMeterDifferentialTest} from "../meter/CurveMeterDifferential.t.sol";
import {CurveMeterBoundsTest} from "../meter/CurveMeterBounds.t.sol";
import {SepoliaPoolManager} from "./SepoliaPoolManager.sol";

/// @title CurveMeter against the deployed Sepolia PoolManager (milestone M2.4)
/// @notice Runs the complete local differential suite (seeded random campaign, deterministic cases, negative
///         controls) with the deployed PoolManager in place of a locally built one. Pools are created fresh on the
///         fork, so the comparison does not depend on third-party pool state.
/// @dev Offline against the recorded deployed bytecode: `forge test --mp "test/fork/*"`. Live fork:
///      `SEPOLIA_RPC_URL=<archive url> forge test --mp "test/fork/*"`. Campaign size per batch: ASSAY_DIFF_CASES.
contract DeployedPoolManagerDifferentialTest is CurveMeterDifferentialTest, SepoliaPoolManager {
    function setUp() public override {
        _useDeployedPoolManager();
        super.setUp();
        assertEq(address(manager), SEPOLIA_POOL_MANAGER);
    }

    function deployFreshManager() internal override(Deployers, SepoliaPoolManager) {
        SepoliaPoolManager.deployFreshManager();
    }

    function test_deployedPoolManager_identity() public view {
        assertEq(address(manager), SEPOLIA_POOL_MANAGER);
        assertEq(SEPOLIA_POOL_MANAGER.codehash, SEPOLIA_POOL_MANAGER_CODEHASH);
        assertEq(address(manager).code.length, 24_009);
    }
}

/// @title CurveMeter caps and revert parity against the deployed Sepolia PoolManager (milestone M2.4)
/// @notice The bounds suite, including cap boundaries (cap equal to the work needed succeeds, one less reverts) and
///         revert parity for invalid inputs, run against the deployed PoolManager.
contract DeployedPoolManagerBoundsTest is CurveMeterBoundsTest, SepoliaPoolManager {
    function setUp() public override {
        _useDeployedPoolManager();
        super.setUp();
        assertEq(address(manager), SEPOLIA_POOL_MANAGER);
    }

    function deployFreshManager() internal override(Deployers, SepoliaPoolManager) {
        SepoliaPoolManager.deployFreshManager();
    }
}
