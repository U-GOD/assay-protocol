// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script} from "forge-std/Script.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

/// @dev Root grant for `PermissionedResolver.initialize` (contracts-v2 0f10caf).
struct ResolverGrant {
    address account;
    uint256 roleBitmap;
}

/// @dev The subset of the live PermissionedResolver used here (docs/DEPLOYMENTS.md, G3).
interface IPermissionedResolverSetup {
    function initialize(ResolverGrant[] calldata grants, bytes[] calldata calls) external;
    function grantSetterRoles(bytes calldata setter, address account) external returns (bool);
    function setText(bytes calldata name, string calldata key, string calldata value) external;
    function grantRootRoles(uint256 roleBitmap, address account) external returns (bool);
    function revokeRootRoles(uint256 roleBitmap, address account) external returns (bool);
    function roles(uint256 resource, address account) external view returns (uint256);
    function roleCount(uint256 resource) external view returns (uint256);
}

/// @title Review resolver setup (M3.2)
/// @notice Deploys an `ERC1967Proxy` of the live `PermissionedResolver` implementation, makes the caller the only
///         text-role administrator, and grants each reviewer `setText` for exactly one key, `assay.review.<id>`, on
///         every name. No other role is granted: in particular nobody holds `ROLE_UPGRADE`, so the proxy cannot be
///         upgraded. Whether the administrator role is kept, moved or renounced is maintainer decision Q-006
///         (`handOffAdmin`). While held, the administrator can also write any reviewer's key (review finding IR-01).
/// @dev The account that sends the grants must be `admin` (the test contract in tests, the broadcaster in the script). Used by `SetupReviewResolver` and by
///      `test/fork/ReviewResolver.fork.t.sol`.
library ReviewResolverSetup {
    /// @notice Live implementation and its runtime code hash (docs/DEPLOYMENTS.md).
    address internal constant IMPLEMENTATION = 0x115eb53F0c60696633855F90b138178Fb40b2b2C;
    bytes32 internal constant IMPLEMENTATION_CODEHASH =
        0x02d6c15c6443251e5d3c5acbd971d66057c8e13ee0d0f046d5c65cd27a20b007;
    /// @notice `PermissionedResolverLib.ROLE_SET_TEXT_ADMIN` at contracts-v2 0f10caf: `(1 << 4) << 128`.
    uint256 internal constant ROLE_SET_TEXT_ADMIN = (uint256(1) << 4) << 128;

    error ImplementationCodeHashMismatch(bytes32 actual);
    error InvalidAdmin();
    error LengthMismatch();
    error InvalidReviewer(uint256 index);
    error InvalidReviewerId(uint256 index);
    error DuplicateReviewerId(uint256 index);

    /// @notice Deploys and configures the review resolver. Reverts before deploying if the implementation code hash
    ///         differs from the pinned one, or if any reviewer entry is invalid.
    function deploy(address admin, address[] memory reviewers, string[] memory ids)
        internal
        returns (IPermissionedResolverSetup rr)
    {
        validateReviewers(reviewers, ids);
        rr = deployProxy(admin);
        grantReviewers(rr, reviewers, ids);
    }

    /// @notice Reverts unless every reviewer is non-zero with a valid, unique id.
    function validateReviewers(address[] memory reviewers, string[] memory ids) internal pure {
        if (reviewers.length != ids.length) revert LengthMismatch();
        for (uint256 i; i < ids.length; i++) {
            if (reviewers[i] == address(0)) revert InvalidReviewer(i);
            if (!_validId(bytes(ids[i]))) revert InvalidReviewerId(i);
            for (uint256 j; j < i; j++) {
                if (keccak256(bytes(ids[j])) == keccak256(bytes(ids[i]))) revert DuplicateReviewerId(i);
            }
        }
    }

    /// @notice Deploys the proxy with `admin` as the only text-role administrator. One contract creation and no
    ///         other transaction, so a deployment script can predict the addresses created after it.
    function deployProxy(address admin) internal returns (IPermissionedResolverSetup rr) {
        if (admin == address(0)) revert InvalidAdmin();
        if (IMPLEMENTATION.codehash != IMPLEMENTATION_CODEHASH) {
            revert ImplementationCodeHashMismatch(IMPLEMENTATION.codehash);
        }
        ResolverGrant[] memory grants = new ResolverGrant[](1);
        grants[0] = ResolverGrant(admin, ROLE_SET_TEXT_ADMIN);
        rr = IPermissionedResolverSetup(
            address(
                new ERC1967Proxy(
                    IMPLEMENTATION, abi.encodeCall(IPermissionedResolverSetup.initialize, (grants, new bytes[](0)))
                )
            )
        );
    }

    /// @notice Grants each reviewer `setText` for its own key. The caller must hold `ROLE_SET_TEXT_ADMIN`.
    function grantReviewers(IPermissionedResolverSetup rr, address[] memory reviewers, string[] memory ids)
        internal
    {
        validateReviewers(reviewers, ids);
        for (uint256 i; i < ids.length; i++) {
            rr.grantSetterRoles(
                abi.encodeCall(IPermissionedResolverSetup.setText, ("", reviewKey(ids[i]), "")), reviewers[i]
            );
        }
    }

    /// @notice Moves the caller's administrator role to `next`, or gives it up if `next` is zero (Q-006). After a
    ///         renunciation nobody can add, replace or revoke a reviewer on this instance.
    function handOffAdmin(IPermissionedResolverSetup rr, address current, address next) internal {
        if (next == current) return;
        if (next != address(0)) rr.grantRootRoles(ROLE_SET_TEXT_ADMIN, next);
        rr.revokeRootRoles(ROLE_SET_TEXT_ADMIN, current);
    }

    /// @notice The record key a reviewer writes.
    function reviewKey(string memory id) internal pure returns (string memory) {
        return string.concat("assay.review.", id);
    }

    /// @dev 1 to 32 bytes of [a-z0-9-], so a key is unambiguous and matches what `AssayResolver` forwards.
    function _validId(bytes memory id) private pure returns (bool) {
        if (id.length == 0 || id.length > 32) return false;
        for (uint256 i; i < id.length; i++) {
            bytes1 c = id[i];
            if (!((c >= "a" && c <= "z") || (c >= "0" && c <= "9") || c == "-")) return false;
        }
        return true;
    }
}

/// @notice `forge script script/SetupReviewResolver.s.sol --rpc-url $SEPOLIA_RPC_URL --account <admin>`
///         with `REVIEW_ADMIN` (the broadcasting account, which becomes the administrator), `REVIEWERS`
///         (comma-separated addresses) and `REVIEWER_IDS` (comma-separated ids). Without `--broadcast` this is a dry
///         run. Broadcasting is a live deployment and needs the maintainer's approval (milestone M4.4).
contract SetupReviewResolver is Script {
    function run() external returns (address reviewResolver) {
        address[] memory reviewers = vm.envAddress("REVIEWERS", ",");
        string[] memory ids = vm.envString("REVIEWER_IDS", ",");
        address admin = vm.envAddress("REVIEW_ADMIN");
        vm.startBroadcast(admin);
        reviewResolver = address(ReviewResolverSetup.deploy(admin, reviewers, ids));
        vm.stopBroadcast();
    }
}
