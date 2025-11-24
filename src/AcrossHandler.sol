// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.20;

import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {AcrossBase} from "./AcrossBase.sol";

/**
 * @title AcrossHandler
 * @author Transaction Assembly
 * @notice Abstract contract that handles messages received from the Across Protocol (via SpokePool)
 * on the destination chain.
 * @dev This contract is designed to be called by the Across SpokePool when a bridged message
 * (and funds) arrives on the destination chain. Its primary role is to process this message,
 * typically by approving the configured `odosRouter` to spend the received tokens and then
 * calling a function on the `odosRouter` with the payload from the message.
 * It inherits `odosRouter` and `spokePool` addresses from `AcrossBase`.
 * This contract is abstract and intended to be inherited by a concrete contract like `Across`.
 */
abstract contract AcrossHandler is AcrossBase {
    using SafeERC20 for IERC20;

    // --- Constants ---

    /**
     * @dev The function selector for the target function in OdosRouter that handles the post-bridge action.
     */
    bytes4 private constant ODOS_ROUTER_TARGET_SELECTOR = 0x30f80b4c;

    // --- Modifiers ---

    /**
     * @notice Ensures that the function can only be called by the configured `spokePool`.
     * @dev This modifier protects functions that should only be callable by the trusted Across SpokePool contract,
     * ensuring that messages are legitimately from the Across Protocol.
     */
    modifier onlySpokePool() {
        if (msg.sender != spokePool) {
            revert("AcrossHandler: Caller is not the configured SpokePool");
        }
        _;
    }

    // --- Constructor ---
    // Inherits constructor from AcrossBase, which is called by the most derived contract (`Across`).

    // --- External Functions ---

    /**
     * @notice Handles a V3 message received from the Across SpokePool after funds have been bridged.
     * @dev This function is expected to be called by the `spokePool` on the destination chain.
     * It performs the following actions:
     * 1. Validates that `tokenSent` is not the zero address and `amount` is greater than zero.
     * 2. Approves the `odosRouter` to spend the full `amount` of `tokenSent`.
     * 3. Calls a target function on the `odosRouter` (identified by `ODOS_ROUTER_TARGET_SELECTOR`)
     * and forwards the `message` payload.
     * Reverts if the OdosRouter call fails, attempting to bubble up the revert reason.
     * The function is `virtual` to allow potential overrides in derived contracts if specific handling is needed,
     * though it's fully implemented here for the common use case.
     * @param tokenSent Address of the ERC20 token received from the bridge (this was the `outputToken` in the `DepositParams` on the source chain).
     * @param amount Amount of `tokenSent` received.
     * @param message Arbitrary byte payload, typically containing ABI-encoded data for the `odosRouter` call (this was the `updatedMessage` from `AcrossHook`).
     */
    function handleV3AcrossMessage(address tokenSent, uint256 amount, address, bytes memory message)
        external
        virtual
        onlySpokePool
    {
        require(tokenSent != address(0), "AcrossHandler: tokenSent cannot be the zero address");
        require(amount > 0, "AcrossHandler: amount must be greater than zero");

        IERC20(tokenSent).safeIncreaseAllowance(odosRouter, amount);

        (bool success, bytes memory returnData) =
            odosRouter.call(abi.encodePacked(ODOS_ROUTER_TARGET_SELECTOR, message));

        if (!success) {
            if (returnData.length > 0) {
                assembly {
                    revert(add(returnData, 0x20), mload(returnData))
                }
            } else {
                revert("AcrossHandler: OdosRouter call failed without a reason");
            }
        }
    }
}
