// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.20;

/*
 * @dev InvokeWayfinderHandler: Another type of contract in the Wayfinder ecosystem that will be deployed after Prompt.
 * @param _from - The address of the caller of invokeWayfinder
 * @param _nativeTokenDestination - The address to which native token was collected to before calling handleInvokeWayfinder
 * @param _promptDestination - The address to which PROMPT was collected to before calling handleInvokeWayfinder
 * @param _id - An id passed by the caller to represent any arbitrary and potentially off-chain event id
 * @param _nativeTokenValue - The amount of native token that was sent to the invokeWayfinder function (and was collected to _nativeTokenDestination)
 * @param _promptValue - The amount of PROMPT that was sent to the invokeWayfinder function (and was collected to _promptDestination)
 * @param _data - Catch-all param allowing callers to pass additional data
 */
interface InvokeWayfinderHandler {
    function handleInvokeWayfinder(
        address _from,
        address _nativeTokenDestination,
        address _promptDestination,
        uint256 _id,
        uint256 _nativeTokenValue,
        uint256 _promptValue,
        bytes memory _data
    ) external;
}
