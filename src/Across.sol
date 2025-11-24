// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.20;

import {AcrossHook} from "./AcrossHook.sol";
import {AcrossHandler} from "./AcrossHandler.sol";
import {AcrossBase} from "./AcrossBase.sol";

/**
 * @title Across Contract
 * @author Transaction Assembly
 * @notice Main integration contract designed to facilitate interactions between an application
 * (like an Odos router) and the Across Protocol for cross-chain operations.
 * @dev This contract acts as a central point, combining two key roles:
 * 1. **Hook Role (via `AcrossHook` inheritance):** It allows OdosRouter
 * to initiate a cross-chain transfer of assets and data through the Across Protocol.
 * This is typically achieved by calling `executeOdosHook`.
 * 2. **Handler Role (via `AcrossHandler` inheritance):** It processes messages and funds
 * received from the Across Protocol on the destination chain. This is typically handled by
 * `handleV3AcrossMessage`, which then might trigger further actions, like a swap on OdosRouter.
 *
 * The contract inherits shared configuration, such as the `odosRouter` and `spokePool` addresses,
 * from `AcrossBase`. These are set as immutable variables for gas efficiency and security,
 * ensuring they are initialized once at deployment and cannot be altered.
 *
 * The typical operational flow is envisioned as:
 * - **On the Source Chain:** OdosRouter (after a swap) calls this contract's
 * `executeOdosHook` function. This function prepares the parameters and calls the `deposit`
 * function on the source chain's Across `spokePool`.
 * - **Cross-Chain Relay:** The Across Protocol relays the funds and the message to the destination chain.
 * - **On the Destination Chain:** The Across `spokePool` on the destination chain calls this contract's
 * `handleV3AcrossMessage` function. This function then typically interacts with the `odosRouter`
 * on the destination chain to perform a subsequent action (e.g., another swap using the bridged funds).
 */
contract Across is AcrossHook, AcrossHandler {
    // --- Constructor ---

    /**
     * @notice Constructor to deploy the Across contract.
     * @dev Initializes the `AcrossBase` contract, which sets the immutable `odosRouter`
     * and `spokePool` addresses. These addresses are essential for the contract's interactions
     * with both the Odos system and the Across Protocol.
     * @param _odosRouter The address of the OdosRouter contract. This router is expected to
     * initiate actions on the source chain (by calling `executeOdosHook`) and to be the target
     * of actions on the destination chain (called by `handleV3AcrossMessage`).
     * @param _spokePool The address of the Across SpokePool contract relevant to the current blockchain.
     * On the source chain, this contract's `executeOdosHook` will call `deposit` on this `_spokePool`.
     * On the destination chain, this `_spokePool` is expected to call this contract's `handleV3AcrossMessage`.
     * @param _weth The address of the WETH contract. This is used to represent the native currency (e.g., ETH) on the current chain.
     */
    constructor(address _odosRouter, address _spokePool, address _weth) AcrossBase(_odosRouter, _spokePool, _weth) {
        // The AcrossBase constructor is explicitly called here, ensuring that odosRouter and
        // spokePool are initialized for the entire inheritance hierarchy (Across, AcrossHook, AcrossHandler).
        // Solidity's C3 linearization ensures that constructors of base contracts (like AcrossHook
        // and AcrossHandler, which now don't have their own explicit constructors taking these
        // parameters) are correctly handled.
        // No further initialization logic is required in this constructor if all shared
        // configuration is managed by AcrossBase.
    }

    // --- Inherited Functionality ---

    /**
     * @notice Functions inherited from `AcrossHook.sol`:
     * @dev - `receive() external payable`: Allows the contract to receive native currency (e.g., ETH)
     * when `executeOdosHook` is called for a native currency bridge deposit.
     * @dev - `executeOdosHook(bytes calldata hookData, uint256[] memory inputAmounts, address sender) external payable virtual`:
     * Handles the initiation of a bridge transfer via Across, typically called by OdosRouter.
     * The `virtual` keyword indicates it could be overridden here if needed, but the base implementation is used by default.
     */

    /**
     * @notice Functions inherited from `AcrossHandler.sol`:
     * @dev - `handleV3AcrossMessage(address tokenSent, uint256 amount, address relayer, bytes memory message) external virtual`:
     * Handles messages and funds received from the Across SpokePool on the destination chain.
     * The `virtual` keyword indicates it could be overridden here if needed, but the base implementation is used by default.
     */
}
