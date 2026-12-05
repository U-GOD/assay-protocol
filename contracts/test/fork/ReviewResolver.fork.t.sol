// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {ReviewResolverSetup, IPermissionedResolverSetup} from "../../script/SetupReviewResolver.s.sol";

interface IResolveText {
    function resolve(bytes calldata name, bytes calldata data) external view returns (bytes memory);
}

interface IUUPS {
    function upgradeToAndCall(address newImplementation, bytes calldata data) external payable;
}

/// @title Review resolver setup on a Sepolia fork (M3.2)
/// @notice Runs the exact setup code of `script/SetupReviewResolver.s.sol` against the live PermissionedResolver
///         implementation. This test contract is the administrator. Nothing is sent to the network.
/// @dev Needs SEPOLIA_RPC_URL; skipped otherwise. Block: SEPOLIA_FORK_BLOCK, default 12265490.
contract ReviewResolverForkTest is Test {
    bytes4 internal constant TEXT = 0x59d1d43c;

    address internal r1 = makeAddr("reviewer1");
    address internal r2 = makeAddr("reviewer2");
    address internal stranger = makeAddr("stranger");
    IPermissionedResolverSetup internal rr;

    bytes internal nameA = abi.encodePacked(uint8(5), "hooka", uint8(5), "assay", uint8(3), "eth", uint8(0));
    bytes internal nameB = abi.encodePacked(uint8(5), "hookb", uint8(5), "assay", uint8(3), "eth", uint8(0));

    function setUp() public {
        string memory rpc = vm.envOr("SEPOLIA_RPC_URL", string(""));
        if (bytes(rpc).length == 0) {
            vm.skip(true);
            return;
        }
        vm.createSelectFork(rpc, vm.envOr("SEPOLIA_FORK_BLOCK", uint256(12_265_490)));
        address[] memory reviewers = new address[](2);
        reviewers[0] = r1;
        reviewers[1] = r2;
        string[] memory ids = new string[](2);
        ids[0] = "r1";
        ids[1] = "audit-co";
        rr = ReviewResolverSetup.deploy(address(this), reviewers, ids);
    }

    function _node(bytes memory name) internal pure returns (bytes32 node) {
        // Two-level names only: <a>.<b>.eth
        uint256 la = uint8(name[0]);
        bytes memory a = new bytes(la);
        for (uint256 i; i < la; i++) {
            a[i] = name[1 + i];
        }
        uint256 lb = uint8(name[1 + la]);
        bytes memory b = new bytes(lb);
        for (uint256 i; i < lb; i++) {
            b[i] = name[2 + la + i];
        }
        node = keccak256(abi.encodePacked(bytes32(0), keccak256("eth")));
        node = keccak256(abi.encodePacked(node, keccak256(b)));
        node = keccak256(abi.encodePacked(node, keccak256(a)));
    }

    function _text(bytes memory name, string memory key) internal view returns (string memory) {
        bytes memory r = IResolveText(address(rr)).resolve(name, abi.encodeWithSelector(TEXT, _node(name), key));
        return abi.decode(r, (string));
    }

    function test_eachReviewerWritesOnlyItsKey_onAnyName() public {
        vm.startPrank(r1);
        rr.setText(nameA, "assay.review.r1", "pass:static-analysis@v1");
        rr.setText(nameB, "assay.review.r1", "fail:reentrancy");
        vm.expectRevert();
        rr.setText(nameA, "assay.review.audit-co", "forged");
        vm.expectRevert();
        rr.setText(nameA, "assay.status", "active");
        vm.expectRevert();
        rr.setText(nameA, "description", "x");
        vm.stopPrank();

        vm.prank(r2);
        rr.setText(nameA, "assay.review.audit-co", "pass:audit@2026-12");

        assertEq(_text(nameA, "assay.review.r1"), "pass:static-analysis@v1");
        assertEq(_text(nameB, "assay.review.r1"), "fail:reentrancy");
        assertEq(_text(nameA, "assay.review.audit-co"), "pass:audit@2026-12");
    }

    function test_outsidersCannotWriteOrGrant() public {
        vm.startPrank(stranger);
        vm.expectRevert();
        rr.setText(nameA, "assay.review.r1", "forged");
        vm.expectRevert();
        rr.grantSetterRoles(abi.encodeCall(IPermissionedResolverSetup.setText, ("", "assay.review.r1", "")), stranger);
        vm.stopPrank();
        // A reviewer cannot extend its own rights either.
        vm.prank(r1);
        vm.expectRevert();
        rr.grantSetterRoles(abi.encodeCall(IPermissionedResolverSetup.setText, ("", "assay.review.r2", "")), r1);
    }

    /// Nobody holds ROLE_UPGRADE, including the administrator, so the proxy's implementation is fixed.
    function test_proxyCannotBeUpgraded() public {
        address impl = ReviewResolverSetup.IMPLEMENTATION;
        vm.expectRevert();
        IUUPS(address(rr)).upgradeToAndCall(impl, "");
        vm.prank(r1);
        vm.expectRevert();
        IUUPS(address(rr)).upgradeToAndCall(impl, "");
    }

    /// The administrator can onboard another reviewer for one key (and, as the trust assumption in Q-006 states,
    /// could grant any text key on this instance; AssayResolver reads only `assay.review.*` from it).
    function test_adminOnboardsReviewer() public {
        address r3 = makeAddr("reviewer3");
        rr.grantSetterRoles(
            abi.encodeCall(IPermissionedResolverSetup.setText, ("", ReviewResolverSetup.reviewKey("r3"), "")), r3
        );
        vm.prank(r3);
        rr.setText(nameA, "assay.review.r3", "pass");
        assertEq(_text(nameA, "assay.review.r3"), "pass");
    }

    function test_invalidInputsRevertBeforeDeploying() public {
        address[] memory one = new address[](1);
        one[0] = r1;
        string[] memory none = new string[](0);
        vm.expectRevert(ReviewResolverSetup.LengthMismatch.selector);
        this.deployExternal(address(this), one, none);

        string[] memory bad = new string[](1);
        bad[0] = "R1";
        vm.expectRevert(abi.encodeWithSelector(ReviewResolverSetup.InvalidReviewerId.selector, 0));
        this.deployExternal(address(this), one, bad);
        bad[0] = "";
        vm.expectRevert(abi.encodeWithSelector(ReviewResolverSetup.InvalidReviewerId.selector, 0));
        this.deployExternal(address(this), one, bad);

        address[] memory two = new address[](2);
        two[0] = r1;
        two[1] = r2;
        string[] memory dup = new string[](2);
        dup[0] = "r1";
        dup[1] = "r1";
        vm.expectRevert(abi.encodeWithSelector(ReviewResolverSetup.DuplicateReviewerId.selector, 1));
        this.deployExternal(address(this), two, dup);

        one[0] = address(0);
        string[] memory ok = new string[](1);
        ok[0] = "r1";
        vm.expectRevert(abi.encodeWithSelector(ReviewResolverSetup.InvalidReviewer.selector, 0));
        this.deployExternal(address(this), one, ok);

        one[0] = r1;
        vm.expectRevert(ReviewResolverSetup.InvalidAdmin.selector);
        this.deployExternal(address(0), one, ok);
    }

    function test_refusesUnexpectedImplementationCode() public {
        vm.etch(ReviewResolverSetup.IMPLEMENTATION, hex"00");
        address[] memory none = new address[](0);
        string[] memory noIds = new string[](0);
        vm.expectRevert(
            abi.encodeWithSelector(ReviewResolverSetup.ImplementationCodeHashMismatch.selector, keccak256(hex"00"))
        );
        this.deployExternal(address(this), none, noIds);
    }

    function deployExternal(address admin, address[] calldata reviewers, string[] calldata ids)
        external
        returns (address)
    {
        return address(ReviewResolverSetup.deploy(admin, reviewers, ids));
    }
}
