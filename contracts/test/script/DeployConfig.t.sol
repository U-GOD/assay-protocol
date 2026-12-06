// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Deploy, AssayDeployment} from "../../script/Deploy.s.sol";

/// @title Deployment configuration from the environment (M4.1)
/// @notice Offline. `Deploy.config()` parses the values documented in `.env.example`, and rejects malformed or
///         placeholder values before anything could be signed. This is the only test that changes the process
///         environment (shared by tests running in parallel), so everything is in one test function.
/// @dev A variable that is missing altogether is checked from the command line (docs/DEPLOYMENTS.md), because a
///      test cannot unset one.
contract DeployConfigTest is Test {
    function test_config_parsesAndRejectsBadValues() public {
        Deploy script = new Deploy();
        address deployer = makeAddr("deployer");
        address admin = makeAddr("admin");
        address r1 = makeAddr("r1");
        address r2 = makeAddr("r2");

        vm.setEnv("DEPLOYER", vm.toString(deployer));
        vm.setEnv("PARENT_LABEL", "assay");
        vm.setEnv("PARENT_DURATION", "315360000");
        vm.setEnv("PARENT_SECRET", vm.toString(bytes32(uint256(7))));
        vm.setEnv("REVIEW_ADMIN", vm.toString(admin));
        vm.setEnv("MIN_BOND", "50000000000000000");
        vm.setEnv("REVIEWERS", string.concat(vm.toString(r1), ",", vm.toString(r2)));
        vm.setEnv("REVIEWER_IDS", "r1,audit-co");
        AssayDeployment.Config memory c = script.config();
        assertEq(c.deployer, deployer);
        assertEq(c.parentLabel, "assay");
        assertEq(c.parentDuration, 315_360_000);
        // DR-04: the printed configuration carries only a hash of the secret.
        assertEq(c.secret, keccak256(abi.encode(bytes32(uint256(7)))));
        assertEq(c.reviewAdmin, admin);
        assertEq(c.minBond, 0.05 ether);
        assertEq(c.reviewers.length, 2);
        assertEq(c.reviewers[1], r2);
        assertEq(c.reviewerIds[1], "audit-co");

        // The zero address is the explicit way to renounce the review admin role (Q-006).
        vm.setEnv("REVIEW_ADMIN", vm.toString(address(0)));
        assertEq(script.config().reviewAdmin, address(0));

        // Placeholders from .env.example and malformed values never parse.
        _rejects("DEPLOYER", "YOUR_DEPLOYER_ADDRESS", vm.toString(deployer));
        _rejects("REVIEW_ADMIN", "YOUR_REVIEW_ADMIN_ADDRESS", vm.toString(admin));
        _rejects("PARENT_SECRET", "YOUR_RANDOM_32_BYTE_HEX_SECRET", vm.toString(bytes32(uint256(7))));
        _rejects("PARENT_DURATION", "YOUR_PARENT_DURATION_SECONDS", "315360000");
        _rejects("PARENT_DURATION", "", "315360000");
        _rejects("DEPLOYER", "", vm.toString(deployer));

        // A duration that does not fit uint64 is rejected, not truncated.
        vm.setEnv("PARENT_DURATION", "18446744073709551616");
        vm.expectRevert(abi.encodeWithSelector(AssayDeployment.InvalidConfig.selector, "parentDuration"));
        script.config();
        vm.setEnv("PARENT_DURATION", "315360000");
        assertEq(script.config().parentDuration, 315_360_000);
    }

    function _rejects(string memory key, string memory bad, string memory good) internal {
        Deploy script = new Deploy();
        vm.setEnv(key, bad);
        vm.expectRevert();
        script.config();
        vm.setEnv(key, good);
    }
}
