// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Deployers} from "v4-core/test/utils/Deployers.sol";
import {IPoolManager} from "v4-core/src/interfaces/IPoolManager.sol";

interface IOwnedPoolManager {
    function owner() external view returns (address);
    function transferOwnership(address newOwner) external;
}

/// @title SepoliaPoolManager (deployed PoolManager test utility)
/// @notice Replaces the locally built PoolManager of v4-core's `Deployers` with the PoolManager deployed on Ethereum
///         Sepolia. The address and code hash come from docs/DEPLOYMENTS.md; a mismatch fails setup instead of
///         silently testing another contract. Two modes:
///
///         - Live fork (SEPOLIA_RPC_URL set): fork Sepolia at SEPOLIA_FORK_BLOCK (default FORK_BLOCK) and use the
///           deployed contract with its on-chain state. Public endpoints serve state only for recent blocks
///           (publicnode on 2026-12-04: a few hundred blocks), so long campaigns need an archive endpoint.
///         - Deployed bytecode (default, offline): place the recorded runtime code of the deployed contract
///           (test/fork/data/sepolia-pool-manager.runtime.hex, read at RECORDED_BLOCK) at the deployed address and
///           set the only nonzero storage slot it had at that block (slot 0, owner). Immutables are part of the
///           runtime code, and the address is the same, so `NoDelegateCall` behaves as deployed. The code hash is
///           checked before use.
///
///         Every test creates fresh pools with fresh tokens, so no other deployed state is read. Ownership is then
///         transferred to the test contract, locally only, so tests can appoint a protocol fee controller.
///         Nothing is sent to the network.
abstract contract SepoliaPoolManager is Deployers {
    address internal constant SEPOLIA_POOL_MANAGER = 0xE03A1074c86CFeDd5C142C4F04F1a1536e203543;
    bytes32 internal constant SEPOLIA_POOL_MANAGER_CODEHASH =
        0x09930125a49f5b95caf8052991cc14d1240dca8b43f42b899115b86867e4bce1;
    uint256 internal constant SEPOLIA_CHAIN_ID = 11_155_111;
    uint256 internal constant FORK_BLOCK = 12_265_490;
    uint256 internal constant RECORDED_BLOCK = 12_270_032;
    address internal constant RECORDED_OWNER = 0x5b73C5498c1E3b4dbA84de0F1833c4a029d90519;
    string internal constant RUNTIME_FILE = "test/fork/data/sepolia-pool-manager.runtime.hex";

    bool internal liveFork;

    /// @notice Selects the live fork or installs the deployed bytecode, then verifies the code hash.
    function _useDeployedPoolManager() internal {
        string memory rpc = vm.envOr("SEPOLIA_RPC_URL", string(""));
        liveFork = bytes(rpc).length != 0;
        if (liveFork) {
            vm.createSelectFork(rpc, vm.envOr("SEPOLIA_FORK_BLOCK", FORK_BLOCK));
            require(block.chainid == SEPOLIA_CHAIN_ID, "SepoliaPoolManager: wrong chain");
        } else {
            vm.etch(SEPOLIA_POOL_MANAGER, vm.parseBytes(vm.readFile(RUNTIME_FILE)));
            vm.store(SEPOLIA_POOL_MANAGER, bytes32(0), bytes32(uint256(uint160(RECORDED_OWNER))));
        }
        require(
            SEPOLIA_POOL_MANAGER.codehash == SEPOLIA_POOL_MANAGER_CODEHASH,
            "SepoliaPoolManager: deployed code hash differs from docs/DEPLOYMENTS.md"
        );
    }

    /// @dev Called by Deployers.deployFreshManagerAndRouters: use the deployed PoolManager instead of a new one.
    function deployFreshManager() internal virtual override {
        manager = IPoolManager(SEPOLIA_POOL_MANAGER);
        address owner = IOwnedPoolManager(SEPOLIA_POOL_MANAGER).owner();
        vm.prank(owner);
        IOwnedPoolManager(SEPOLIA_POOL_MANAGER).transferOwnership(address(this));
    }
}
