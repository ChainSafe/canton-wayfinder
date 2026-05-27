// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.20;

interface IWrappedToken {
    function mint(address to, uint256 amount) external;
    function burnFrom(address from, uint256 amount) external;
}

interface IPromptToken {
    /**
     * @dev Fired when a new gateway (i.e. wayfinder handler contract) is registered
     * @param contractAddress - The address of the newly registered wayfinder handler contract
     * @param nativeTokenDestinationAddress - The address to which native token was collected
     * @param promptDestinationAddress - The address to which PRIME was collected
     */
    event WayfinderGatewayRegistered(
        address indexed contractAddress,
        address indexed nativeTokenDestinationAddress,
        address indexed promptDestinationAddress
    );

    /**
     * @dev Fired when the handler is invoked
     * @param from - The address of the invoker
     * @param nativeTokenDestination - The address to which native token was collected
     * @param promptDestination - The address to which PRIME was collected
     * @param id - The arbitrary identifier used for tracking
     * @param nativeTokenValue - The amount of native token that was sent
     * @param promptValue - The amount of PRIME that was sent
     * @param data - Additional data that was sent
     */
    event WayfinderInvoked(
        address indexed from,
        address indexed nativeTokenDestination,
        address indexed promptDestination,
        uint256 id,
        uint256 nativeTokenValue,
        uint256 promptValue,
        bytes data
    );
}
