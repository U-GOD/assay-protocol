// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Deploy, AssayDeployment} from "../../script/Deploy.s.sol";
import {ReviewResolverSetup, IPermissionedResolverSetup} from "../../script/SetupReviewResolver.s.sol";
import {AssayRegistry} from "../../src/registry/AssayRegistry.sol";
import {AssayResolver} from "../../src/registry/AssayResolver.sol";
import {IAssayRegistry} from "../../src/interfaces/IAssayRegistry.sol";
import {OwnableHookStub} from "../utils/NamerStubs.sol";

interface IETHRegistryRoles {
    function getTokenId(uint256 anyId) external view returns (uint256);
    function grantRoles(uint256 anyId, uint256 roleBitmap, address account) external returns (bool);
}

interface IURDeploy {
    function resolve(bytes calldata name, bytes calldata data) external view returns (bytes memory, address);
}

/// @title Deployment dry run on a Sepolia fork (M4.1)
/// @notice Runs the `Deploy` script's own phases against the live ENSv2 set and the deployed PoolManager, inside the
///         fork: nothing is broadcast to a network. Each test passes its own configuration and manifest path (the
///         process environment is shared by tests running in parallel); manifests go to `deployments/dry-run/`,
///         which git ignores. Environment parsing is tested offline in
///         `test/script/DeployConfig.t.sol`.
/// @dev Needs SEPOLIA_RPC_URL; skipped otherwise. Block: SEPOLIA_FORK_BLOCK, default 12265490.
contract DeployForkTest is Test {
    address internal constant UR = 0xeEeEEEeE14D718C2B47D9923Deab1335E144EeEe;

    Deploy internal script;
    address internal deployer = makeAddr("deployer");
    address internal reviewer = makeAddr("reviewer");
    address internal multisig = makeAddr("multisig");
    string internal label;

    function setUp() public {
        string memory rpc = vm.envOr("SEPOLIA_RPC_URL", string(""));
        if (bytes(rpc).length == 0) {
            vm.skip(true);
            return;
        }
        vm.createSelectFork(rpc, vm.envOr("SEPOLIA_FORK_BLOCK", uint256(12_265_490)));
        label = _freeLabel();
        script = new Deploy();
    }

    function _config() internal view returns (AssayDeployment.Config memory c) {
        c.deployer = deployer;
        c.parentLabel = label;
        c.parentDuration = 365 days;
        c.secret = keccak256("m4.1 dry run secret");
        c.minBond = 0.05 ether;
        c.reviewAdmin = address(0);
        c.reviewers = new address[](1);
        c.reviewers[0] = reviewer;
        c.reviewerIds = new string[](1);
        c.reviewerIds[0] = "r1";
    }

    function _file(string memory name) internal pure returns (string memory) {
        return string.concat("deployments/dry-run/", name, ".json");
    }

    function _freeLabel() internal view returns (string memory l) {
        for (uint256 i; i < 50; i++) {
            l = string.concat("assaym4dry", vm.toString(i));
            (bool ok, bytes memory ret) =
                AssayDeployment.ETH_REGISTRAR.staticcall(abi.encodeWithSignature("isAvailable(string)", l));
            if (ok && abi.decode(ret, (bool))) return l;
        }
        revert("no free label");
    }

    function _dns(string memory a) internal view returns (bytes memory) {
        return abi.encodePacked(uint8(bytes(a).length), a, uint8(bytes(label).length), label, uint8(3), "eth", uint8(0));
    }

    function _run(AssayDeployment.Config memory c, string memory file)
        internal
        returns (AssayDeployment.Plan memory p, AssayDeployment.Result memory r)
    {
        p = script.commitWith(c, file);
        vm.warp(block.timestamp + 61);
        r = script.deployAndRegisterWith(c, file);
    }

    /// Full two-phase run: commit, wait, deploy and register, check; then a hook registered on the new deployment is
    /// canonical (plan M4.1 acceptance) and resolves through the live Universal Resolver.
    function test_dryRun_endToEnd() public {
        AssayDeployment.Config memory c = _config();
        string memory file = _file("endToEnd");
        AssayDeployment.Plan memory p = script.commitWith(c, file);
        assertEq(p.registry.code.length, 0, "phase 1 deploys nothing");
        assertEq(vm.parseJsonString(vm.readFile(file), ".stage"), "committed");
        assertEq(vm.parseJsonAddress(vm.readFile(file), ".contracts.registry"), p.registry);
        assertEq(vm.parseJsonUint(vm.readFile(file), ".firstNonce"), p.firstNonce);
        assertFalse(vm.keyExistsJson(vm.readFile(file), ".deploymentBlock"), "no deployment block before phase 2");

        vm.warp(block.timestamp + 61);
        AssayDeployment.Result memory r = script.deployAndRegisterWith(c, file);
        assertGt(r.parentExpiry, block.timestamp + 364 days);
        string memory j = vm.readFile(file);
        assertEq(vm.parseJsonString(j, ".stage"), "registered");
        assertEq(vm.parseJsonUint(j, ".parentExpiry"), r.parentExpiry);
        assertEq(vm.parseJsonUint(j, ".parentTokenId"), r.parentTokenId);
        assertEq(vm.parseJsonAddress(j, ".reviewAdmin"), address(0));
        // The SDK reads events from deploymentBlock: it must not be after the first creation.
        uint256 deploymentBlock = vm.parseJsonUint(j, ".deploymentBlock");
        assertGt(deploymentBlock, 0);
        assertLe(deploymentBlock, block.number);
        assertEq(script.checkWith(c, file), r.parentExpiry);

        AssayRegistry registry = AssayRegistry(p.registry);
        assertEq(registry.deployer(), deployer);

        // Review resolver: the reviewer writes only its key; the administrator role was renounced.
        IPermissionedResolverSetup review = IPermissionedResolverSetup(p.reviewResolver);
        vm.prank(reviewer);
        review.setText(_dns("x"), "assay.review.r1", "ok");
        vm.prank(reviewer);
        vm.expectRevert();
        review.setText(_dns("x"), "assay.review.r2", "no");
        assertEq(review.roleCount(0), 0, "no root role left");
        bytes memory setter = abi.encodeCall(IPermissionedResolverSetup.setText, ("", "assay.review.r2", ""));
        vm.prank(deployer);
        vm.expectRevert();
        review.grantSetterRoles(setter, deployer);

        // Acceptance: canonicalHook is true for a test hook name on the new deployment.
        address op = makeAddr("operator");
        address stub = address(new OwnableHookStub(op));
        // Place the stub at an address with only supported permission bits (D-023), like the other fork suites.
        address hook = address(uint160(uint256(keccak256("m4.1 hook"))) & ~uint160(0x3FFF) | uint160(0xC4));
        vm.etch(hook, stub.code);
        vm.store(hook, bytes32(0), bytes32(uint256(uint160(op))));
        vm.prank(op);
        registry.register("demo", hook, IAssayRegistry.Hallmark(3000, 10, 10, 0), address(0));
        (address h, IAssayRegistry.Status s) = AssayResolver(p.resolver).canonicalHook(_dns("demo"));
        assertEq(h, hook);
        assertEq(uint8(s), uint8(IAssayRegistry.Status.Registered));
        (bytes memory ret,) =
            IURDeploy(UR).resolve(_dns("demo"), abi.encodeWithSelector(0x59d1d43c, _node(_dns("demo")), "assay.status"));
        assertEq(abi.decode(ret, (string)), "registered");
    }

    /// Q-006 alternative: the administrator role moved to another account (for example a multisig).
    function test_reviewAdmin_moved() public {
        AssayDeployment.Config memory c = _config();
        c.reviewAdmin = multisig;
        (AssayDeployment.Plan memory p,) = _run(c, _file("adminMoved"));
        IPermissionedResolverSetup review = IPermissionedResolverSetup(p.reviewResolver);
        assertEq(review.roles(0, multisig), ReviewResolverSetup.ROLE_SET_TEXT_ADMIN);
        assertEq(review.roles(0, deployer), 0);
        bytes memory setter = abi.encodeCall(IPermissionedResolverSetup.setText, ("", "assay.review.r2", ""));
        vm.prank(multisig);
        review.grantSetterRoles(setter, makeAddr("r2"));
    }

    /// Q-006 alternative: the deployer keeps the administrator role.
    function test_reviewAdmin_keptByDeployer() public {
        AssayDeployment.Config memory c = _config();
        c.reviewAdmin = deployer;
        (AssayDeployment.Plan memory p,) = _run(c, _file("adminKept"));
        assertEq(
            IPermissionedResolverSetup(p.reviewResolver).roles(0, deployer), ReviewResolverSetup.ROLE_SET_TEXT_ADMIN
        );
    }

    function test_phase2_refusesIfNonceMoved() public {
        AssayDeployment.Config memory c = _config();
        string memory file = _file("nonceMoved");
        AssayDeployment.Plan memory p = script.commitWith(c, file);
        vm.warp(block.timestamp + 61);
        vm.setNonce(deployer, uint64(p.firstNonce + 1)); // the deployer sent another transaction in between
        vm.expectRevert(abi.encodeWithSelector(AssayDeployment.NonceMoved.selector, p.firstNonce, p.firstNonce + 1));
        script.deployAndRegisterWith(c, file);
    }

    function test_phase2_refusesTooEarlyOrTooLate() public {
        AssayDeployment.Config memory c = _config();
        string memory file = _file("timing");
        script.commitWith(c, file);
        vm.expectPartialRevert(AssayDeployment.CommitmentTooNew.selector);
        script.deployAndRegisterWith(c, file);
        // DR-07: less than COMMITMENT_MARGIN left before MAX_COMMITMENT_AGE is already too late.
        vm.warp(block.timestamp + 1 days - 30 minutes);
        vm.expectPartialRevert(AssayDeployment.CommitmentTooOld.selector);
        script.deployAndRegisterWith(c, file);
        vm.warp(block.timestamp + 1 hours);
        vm.expectPartialRevert(AssayDeployment.CommitmentTooOld.selector);
        script.deployAndRegisterWith(c, file);
    }

    function test_phase2_refusesIfConfigChanged() public {
        AssayDeployment.Config memory c = _config();
        string memory file = _file("configChanged");
        script.commitWith(c, file);
        vm.warp(block.timestamp + 61);
        c.parentDuration = 730 days;
        vm.expectRevert(
            abi.encodeWithSelector(AssayDeployment.CheckFailed.selector, "commitment does not match the configuration")
        );
        script.deployAndRegisterWith(c, file);
    }

    function test_preflight_rejectsBadConfig() public {
        string memory file = _file("badConfig");
        AssayDeployment.Config memory c = _config();
        c.parentLabel = "Assay";
        vm.expectRevert(abi.encodeWithSelector(AssayDeployment.InvalidConfig.selector, "parentLabel"));
        script.commitWith(c, file);
        c = _config();
        c.parentDuration = 1 days;
        vm.expectRevert(abi.encodeWithSelector(AssayDeployment.InvalidConfig.selector, "parentDuration"));
        script.commitWith(c, file);
        c = _config();
        c.secret = bytes32(0);
        vm.expectRevert(abi.encodeWithSelector(AssayDeployment.InvalidConfig.selector, "secret"));
        script.commitWith(c, file);
        c = _config();
        c.reviewerIds[0] = "R1";
        vm.expectRevert(abi.encodeWithSelector(ReviewResolverSetup.InvalidReviewerId.selector, 0));
        script.commitWith(c, file);
        c = _config();
        c.parentLabel = "eth"; // registered on the live registry
        vm.expectRevert(abi.encodeWithSelector(AssayDeployment.LabelUnavailable.selector, "eth"));
        script.commitWith(c, file);
    }

    function test_check_failsOnWrongConfig() public {
        AssayDeployment.Config memory c = _config();
        string memory file = _file("check");
        _run(c, file);
        c.minBond = 1 ether;
        vm.expectRevert(abi.encodeWithSelector(AssayDeployment.CheckFailed.selector, "vault min bond"));
        script.checkWith(c, file);
        c = _config();
        c.reviewAdmin = multisig;
        vm.expectRevert(abi.encodeWithSelector(AssayDeployment.CheckFailed.selector, "review resolver root roles"));
        script.checkWith(c, file);
    }

    /// DR-05 (a): a second holder of a parent routing role is caught, because AssayResolver then stops answering
    /// canonically. The registry holds the admin roles, so it can grant ROLE_SET_RESOLVER to someone else.
    function test_check_failsOnSecondRoutingRoleHolder() public {
        AssayDeployment.Config memory c = _config();
        string memory file = _file("soleRoles");
        (AssayDeployment.Plan memory p,) = _run(c, file);
        uint256 tokenId = IETHRegistryRoles(AssayDeployment.ETH_REGISTRY).getTokenId(uint256(keccak256(bytes(label))));
        vm.prank(p.registry);
        IETHRegistryRoles(AssayDeployment.ETH_REGISTRY).grantRoles(tokenId, 1 << 24, multisig); // ROLE_SET_RESOLVER
        vm.expectRevert(
            abi.encodeWithSelector(
                AssayDeployment.CheckFailed.selector, "registry is not the sole holder of the parent routing roles"
            )
        );
        script.checkWith(c, file);
    }

    function _node(bytes memory name) internal pure returns (bytes32) {
        return _nodeAt(name, 0);
    }

    function _nodeAt(bytes memory name, uint256 off) internal pure returns (bytes32) {
        uint256 len = uint8(name[off]);
        if (len == 0) return bytes32(0);
        bytes memory l = new bytes(len);
        for (uint256 i; i < len; i++) {
            l[i] = name[off + 1 + i];
        }
        return keccak256(abi.encodePacked(_nodeAt(name, off + 1 + len), keccak256(l)));
    }
}
