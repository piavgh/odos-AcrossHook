// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.20;

/**
 * @title AcrossBase
 * @author Transaction Assembly
 * @notice Base contract holding shared immutable state variables (odosRouter, spokePool, WETH)
 * and their initialization logic for contracts interacting with Odos and Across.
 * @dev This contract ensures that `odosRouter`, `spokePool`, and `WETH` addresses are set
 * immutably upon deployment and are accessible to inheriting contracts.
 * Using immutable variables here is gas-efficient as their values are embedded
 * directly into the contract's runtime bytecode.
 * This contract is abstract and intended to be inherited.
 */
abstract contract AcrossBase {
    // --- Immutable State Variables ---

    /**
     * @notice The address of the OdosRouter contract.
     * @dev This address is set at deployment and cannot be changed. It is used by
     * inheriting contracts to interact with the Odos protocol.
     */
    address public immutable odosRouter;

    /**
     * @notice The address of the Across SpokePool contract for the current chain.
     * @dev This address is set at deployment and cannot be changed. It is used by
     * inheriting contracts to interact with the Across Protocol's SpokePool.
     */
    address public immutable spokePool;

    /**
     * @notice The address of the WETH contract on the current chain.
     * @dev This address is set at deployment and cannot be changed. It is used for
     * native token handling instead of address(0).
     */
    address public immutable WETH;

    // --- Constructor ---

    /**
     * @notice Initializes the AcrossBase contract with OdosRouter, SpokePool, and WETH addresses.
     * @dev Stores the provided addresses in immutable state variables.
     * Reverts if any address is the zero address.
     * @param _odosRouter The address of the OdosRouter contract.
     * @param _spokePool The address of the SpokePool contract on the current chain.
     * @param _weth The address of the WETH contract on the current chain.
     */
    constructor(address _odosRouter, address _spokePool, address _weth) {
        // Input validation for constructor arguments
        require(_odosRouter != address(0), "AcrossBase: odosRouter cannot be the zero address");
        require(_spokePool != address(0), "AcrossBase: spokePool cannot be the zero address");
        require(_weth != address(0), "AcrossBase: WETH address cannot be zero");

        odosRouter = _odosRouter;
        spokePool = _spokePool;
        WETH = _weth;
    }
}
