// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.20;

import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IOdosRouterV3} from "@odos/interfaces/IOdosRouterV3.sol";

import {AcrossBase} from "./AcrossBase.sol";

/**
 * @title AcrossHook
 * @author Transaction Assembly
 * @notice Handles the hook logic initiated by an OdosRouter to perform actions via the Across Protocol.
 * @dev This contract is designed to be called by an OdosRouter (e.g., as a post-swap hook).
 * It prepares parameters for an Across bridge deposit, including scaling amounts based on actual inputs,
 * and then calls the Across SpokePool to execute the deposit.
 * It inherits `odosRouter`, `spokePool`, and `WETH` addresses from `AcrossBase`.
 * This contract is abstract and intended to be inherited by a concrete contract like `Across`.
 */
abstract contract AcrossHook is AcrossBase {
    using SafeERC20 for IERC20;

    // --- Constants ---

    /**
     * @dev The function selector for the SpokePool's deposit function.
     * This corresponds to: `deposit(address,address,address,address,uint256,uint256,uint256,address,uint32,uint32,uint32,bytes)`
     * Using a constant for the selector saves gas compared to computing it at runtime.
     */
    bytes4 private constant SPOKEPOOL_DEPOSIT_SELECTOR = 0x7b939232;

    // --- Events ---

    /**
     * @notice Emitted when a cross-chain swap is initiated
     * @param sender The address initiating the swap
     * @param recipient The address that will receive the funds on the destination chain
     * @param bridgeToken The token being bridged
     * @param amount The amount being bridged
     * @param feePercentage The fee percentage in basis points (1/10000)
     * @param destinationChainId The chain ID of the destination network
     */
    event CrossChainSwapInitiated(
        address indexed sender,
        address indexed recipient,
        address indexed bridgeToken,
        uint256 amount,
        uint256 feePercentage,
        uint256 destinationChainId
    );

    // --- Structs ---

    /**
     * @notice Parameters required for depositing funds into the Across Protocol with fee handling.
     * @dev This struct contains all necessary details for the Across bridge operation including fee parameters.
     * The fee is taken from the input amount before bridging, specified in basis points (1/10000).
     * For native token handling:
     * - Use WETH address for inputToken when depositing native currency (e.g., ETH)
     * - Use WETH address for outputToken when expecting native currency on the destination chain
     * The SpokePool always uses WETH for native token handling, never address(0)
     */
    struct AcrossDepositWithFee {
        address depositor; // The address initiating the deposit on the source chain.
        address recipient; // The address that will receive the funds on the destination chain.
        address inputToken; // The ERC20 token address being deposited (WETH for native currency like ETH).
        address outputToken; // The ERC20 token address to be received on the destination chain (WETH for native currency).
        uint256 inputAmount; // The original quoted amount of `inputToken` for the bridge.
        uint256 outputAmount; // The original quoted amount of `outputToken` expected on the destination.
        uint256 destinationChainId; // The chain ID of the destination network.
        address exclusiveRelayer; // Optional: if specified, only this relayer can fill the deposit. (address(0) for any relayer).
        uint32 quoteTimestamp; // Timestamp when the quote for this deposit was generated.
        uint32 fillDeadline; // Timestamp by which the deposit must be relayed.
        uint32 exclusivityParameter; // A time window (in seconds) during which the `exclusiveRelayer` has exclusive rights to fill.
        bytes message; // Arbitrary message payload. Contains ABI-encoded data for a subsequent call on the destination chain (e.g., Odos swap parameters).
        uint256 feePercentage; // Fee percentage in basis points (1/10000)
        address feeRecipient; // Address to receive the fee
    }

    // --- Modifiers ---

    /**
     * @notice Ensures that the function can only be called by the configured `odosRouter`.
     * @dev This modifier protects functions that should only be callable by the trusted OdosRouter contract.
     */
    modifier onlyOdosRouter() {
        if (msg.sender != odosRouter) {
            revert("AcrossHook: Caller is not the configured OdosRouter");
        }
        _;
    }

    // --- Constructor ---
    // Inherits constructor from AcrossBase, which is called by the most derived contract (`Across`).

    // --- External Functions ---

    /**
     * @notice Allows the contract to receive Ether.
     * @dev This is necessary if `inputToken` in `AcrossDepositWithFee` is WETH, indicating a native currency deposit
     * (e.g., ETH) to the SpokePool, which requires `msg.value` to be forwarded.
     */
    receive() external payable {}

    /**
     * @notice Called by OdosRouter to prepare and execute a deposit to the Across SpokePool.
     * @dev This function performs several steps:
     * 1. Validates input parameters and decodes the hook data
     * 2. Handles fee calculation and transfer if applicable
     * 3. Calculates the scaled output amount based on actual input after fees
     * 4. Updates the destination chain message with new amounts
     * 5. Prepares and executes the SpokePool deposit call
     * @param hookData ABI-encoded AcrossDepositWithFee struct containing bridge parameters and fee configuration
     * @param inputAmounts Array containing the actual input amount at index 0
     */
    function executeOdosHook(bytes calldata hookData, uint256[] memory inputAmounts, address)
        external
        payable
        virtual
        onlyOdosRouter
    {
        require(inputAmounts.length > 0, "AcrossHook: inputAmounts array must not be empty");
        AcrossDepositWithFee memory params = _decodeHookData(hookData);
        require(params.feePercentage <= 10000, "AcrossHook: Fee percentage cannot exceed 100%");
        require(params.inputToken != address(0), "AcrossHook: inputToken cannot be the zero address");
        require(params.outputToken != address(0), "AcrossHook: outputToken cannot be the zero address");

        uint256 actualInputAmount = inputAmounts[0];
        require(actualInputAmount > 0, "AcrossHook: Actual input amount must be greater than zero");
        require(
            params.inputAmount > 0,
            "AcrossHook: Original inputAmount in params cannot be zero (to prevent division by zero)"
        );

        uint256 amountAfterFee = _handleFees(params, actualInputAmount);

        uint256 newCalculatedOutputAmount =
            _calculateOutputAmount(amountAfterFee, params.inputAmount, params.outputAmount);
        require(newCalculatedOutputAmount > 0, "AcrossHook: Calculated output amount must be greater than zero");

        bytes memory updatedMessage = _updateMessage(params.message, newCalculatedOutputAmount);

        bytes memory callData =
            _prepareSpokePoolCallData(params, amountAfterFee, newCalculatedOutputAmount, updatedMessage);

        _executeSpokePoolCall(params.inputToken, amountAfterFee, callData);

        emit CrossChainSwapInitiated(
            params.depositor,
            params.recipient,
            params.inputToken,
            actualInputAmount,
            params.feePercentage,
            params.destinationChainId
        );
    }

    /**
     * @dev Executes the call to the SpokePool contract and handles any errors.
     * @notice Forwards native token value if required and bubbles up any revert reasons.
     * @param inputToken The token being deposited (WETH for native token)
     * @param amount The amount being deposited
     * @param callData The encoded call data for the SpokePool deposit function
     * @dev Reverts with the original error message if available, or a generic message if not
     */
    function _executeSpokePoolCall(address inputToken, uint256 amount, bytes memory callData) internal {
        if (inputToken != WETH) {
            IERC20(inputToken).safeIncreaseAllowance(spokePool, amount);
        }

        (bool success, bytes memory returnData) = spokePool.call{value: inputToken == WETH ? amount : 0}(callData);

        if (!success) {
            // If there's return data, forward the revert reason
            if (returnData.length > 0) {
                assembly {
                    revert(add(returnData, 0x20), mload(returnData))
                }
            }
            revert("AcrossHook: SpokePool deposit call failed without a reason");
        }
    }

    // --- Internal Functions ---

    /**
     * @dev Decodes the ABI-encoded AcrossDepositWithFee from hookData.
     * @notice Validates minimum length requirement to ensure safe decoding.
     * @param hookData The raw bytes data to decode
     * @return params The decoded AcrossDepositWithFee struct
     * @dev Reverts if hookData length is insufficient for safe decoding
     */
    function _decodeHookData(bytes calldata hookData) internal pure returns (AcrossDepositWithFee memory params) {
        require(hookData.length >= 32, "AcrossHook: hookData is too short to decode AcrossDepositWithFee");
        params = abi.decode(hookData, (AcrossDepositWithFee));
    }

    /**
     * @dev Updates the nested message payload for destination chain operations.
     * @notice Decodes the original message, updates the input amount, and re-encodes.
     * @param originalMessage The original ABI-encoded message containing swap details
     * @param newSwapInputAmount The new input amount for the destination chain swap
     * @return updatedMessage The re-encoded message with updated input amount
     * @dev Requires minimum message length of 96 bytes for the required components
     */
    function _updateMessage(bytes memory originalMessage, uint256 newSwapInputAmount)
        internal
        pure
        returns (bytes memory updatedMessage)
    {
        // Assumes originalMessage encodes (swapTokenInfo, bytes, address, swapReferralInfo)
        require(originalMessage.length >= 96, "AcrossHook: originalMessage is too short to decode swap details"); // Min for 3 non-dynamic parts

        (
            IOdosRouterV3.swapTokenInfo memory tokenInfo,
            bytes memory pathDefinition,
            address executor,
            IOdosRouterV3.swapReferralInfo memory referralInfo
        ) = abi.decode(originalMessage, (IOdosRouterV3.swapTokenInfo, bytes, address, IOdosRouterV3.swapReferralInfo));

        tokenInfo.inputAmount = newSwapInputAmount;

        updatedMessage = abi.encode(tokenInfo, pathDefinition, executor, referralInfo);
    }

    /**
     * @dev Handles fee calculation and transfer for a given input amount.
     * @notice Calculates and transfers fees if both feePercentage > 0 and feeRecipient is set.
     * Handles both native token and ERC20 token fee transfers.
     * @param params The deposit parameters containing fee configuration and token info
     * @param amount The amount to calculate and deduct fees from
     * @return amountAfterFee The amount remaining after fee deduction (returns original amount if no fees apply)
     */
    function _handleFees(AcrossDepositWithFee memory params, uint256 amount)
        internal
        returns (uint256 amountAfterFee)
    {
        // Default to full amount if no fees apply
        amountAfterFee = amount;

        // Only calculate and transfer fee if both percentage and recipient are set
        if (params.feePercentage > 0 && params.feeRecipient != address(0)) {
            uint256 feeAmount = (amount * params.feePercentage) / 10000;
            amountAfterFee = amount - feeAmount;

            if (params.inputToken == WETH) {
                // Handle native token fee
                (bool feeSuccess,) = params.feeRecipient.call{value: feeAmount}("");
                require(feeSuccess, "AcrossHook: Fee transfer failed");
            } else {
                // Handle ERC20 token fee
                IERC20(params.inputToken).safeTransfer(params.feeRecipient, feeAmount);
            }
        }
    }

    /**
     * @dev Calculates the scaled output amount based on the actual input amount after fees.
     * @notice Uses 1e18 precision for scaling factor calculations to maintain precision.
     * @param actualAmount The actual amount being used (after fees)
     * @param originalInputAmount The original input amount from the quote
     * @param originalOutputAmount The original output amount from the quote
     * @return The scaled output amount, calculated as (originalOutputAmount * actualAmount) / originalInputAmount
     */
    function _calculateOutputAmount(uint256 actualAmount, uint256 originalInputAmount, uint256 originalOutputAmount)
        internal
        pure
        returns (uint256)
    {
        uint256 scalingFactor = (actualAmount * 1e18) / originalInputAmount;
        return (originalOutputAmount * scalingFactor) / 1e18;
    }

    /**
     * @dev Prepares the call data for the SpokePool deposit function.
     * @notice Encodes all necessary parameters and appends the required suffix.
     * @param params The deposit parameters containing all bridge configuration
     * @param amountAfterFee The actual amount being deposited after fees
     * @param calculatedOutputAmount The scaled output amount for the destination chain
     * @param updatedMessage The updated message payload containing destination chain instructions
     * @return The complete encoded call data ready for the SpokePool deposit call
     */
    function _prepareSpokePoolCallData(
        AcrossDepositWithFee memory params,
        uint256 amountAfterFee,
        uint256 calculatedOutputAmount,
        bytes memory updatedMessage
    ) internal pure returns (bytes memory) {
        bytes memory callData = abi.encodeWithSelector(
            SPOKEPOOL_DEPOSIT_SELECTOR,
            params.depositor,
            params.recipient,
            params.inputToken,
            params.outputToken,
            amountAfterFee,
            calculatedOutputAmount,
            params.destinationChainId,
            params.exclusiveRelayer,
            params.quoteTimestamp,
            params.fillDeadline,
            params.exclusivityParameter,
            updatedMessage
        );
        return bytes.concat(callData, hex"1dc0de0080");
    }
}
