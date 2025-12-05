// SPDX-License-Identifier: MIT

pragma solidity ^0.8.20;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {OFT} from "@layerzerolabs/oft-evm/contracts/OFT.sol";
import {ERC20Burnable} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";

import {IPromptToken} from "./interfaces/IPromptToken.sol";
import {InvokeWayfinderHandler} from "./interfaces/InvokeWayfinderHandler.sol";

contract PromptToken is
    IPromptToken,
    OFT,
    ReentrancyGuard,
    ERC20Burnable,
    AccessControl
{
    /**
     * @notice ERC20 Name of the token: Prompt
     * @dev ERC20 function name() public view returns (string)
     * @dev Field is declared public: getter name() is created when compiled,
     *      it returns the name of the token.
     */
    string internal constant NAME = "Prompt";

    /**
     * @notice ERC20 Symbol of the token: PROMPT
     * @dev ERC20 function symbol() public view returns (string)
     * @dev Field is declared public: getter symbol() is created when compiled,
     *      it returns the symbol of the token
     */
    string internal constant SYMBOL = "PROMPT";

    /**
     * @notice Total supply of the token: 1,000,000,000
     * @dev ERC20 `function totalSupply() public view returns (uint256)`
     * @dev Field is declared public: getter totalSupply() is created when compiled,
     *      it returns the amount of tokens in existence.
     */
    uint256 internal constant SUPPLY = 1_000_000_000_000_000_000_000_000_000;

    /**
     * @dev Use INVOKE_WAYFINDER_CONFIGURATION_ROLE as DEFAULT_ADMIN_ROLE.
     *      Addresses with this role can set the invokeWayfinderHandlerContractAddress, set the
     *      invokeWayfinderDestination, and grant/revoke the INVOKE_WAYFINDER_CONFIGURATION_ROLE to other addresses
     */
    bytes32 public constant INVOKE_WAYFINDER_CONFIGURATION_ROLE =
        DEFAULT_ADMIN_ROLE;

    /**
     * @notice WayfinderGateway record stores the details of an WayfinderGateways contract
     */
    struct WayfinderGateway {
        address nativeTokenDestinationAddress;
        address promptDestinationAddress;
        InvokeWayfinderHandler invokeWayfinderHandler;
    }

    /**
     * @notice a record of all WayfinderGateways
     */
    mapping(address => WayfinderGateway) public wayfinderGateways;

    constructor(
        address _lzEndpoint
    ) OFT(NAME, SYMBOL, _lzEndpoint, address(this)) {
        _grantRole(INVOKE_WAYFINDER_CONFIGURATION_ROLE, msg.sender);
        // Commeting this check for test on Sepolia
        // if (block.chainid == 1) {
        _mint(msg.sender, SUPPLY);
        //}
    }

    /**
     * @notice Allow the caller to send PROMPT to the Wayfinder Ecosystem of smart
     *         contracts. PROMPT are collected to the destination address,
     *         handler is invoked to trigger downstream logic and events
     * @dev We do a transfer call as opposed to a transferFrom because normally when you call
     *      transferFrom from another contract, _msgSender() would be that contract itself, but since
     *      we are calling transferFrom from within the erc20 itself, the _msgSender() returns the caller
     *      From the following two lines, it will error out because 'from == wayfinderer'
     *      address wayfinderer = _msgSender();
     *      _wayfinderAllowance(from, wayfinderer, amount);
     *
     * @param _handlerAddress The address of the deployed and registered
     *        WayfinderGateways contract
     * @param _id An id passed by the caller to represent any arbitrary and
     *        potentially off-chain event id
     * @param _promptValue The amount of PROMPT that was sent to the
     *        invokeWayfinder function (and was collected to _destination)
     * @param _data Catch-all param to allow the caller to pass additional
     *        data to the handler
     */
    function invokeWayfinder(
        address _handlerAddress,
        uint256 _id,
        uint256 _promptValue,
        bytes memory _data
    ) public payable nonReentrant {
        require(msg.value + _promptValue > 0, "No msg.value or PROMPT");

        WayfinderGateway memory gateway = wayfinderGateways[_handlerAddress];

        require(
            gateway.promptDestinationAddress != address(0),
            "not a handler"
        );

        if (msg.value > 0) {
            (bool sent, ) = gateway.nativeTokenDestinationAddress.call{
                value: msg.value
            }("");
            require(sent, "Failed to send native token");
        }

        // Transfer uses _msgSender() PROMPT from user, not from the OFT contract itself
        if (_promptValue > 0) {
            transfer(gateway.promptDestinationAddress, _promptValue);
        }

        // invoke the handler function with all transaction data
        InvokeWayfinderHandler(_handlerAddress).handleInvokeWayfinder(
            _msgSender(),
            gateway.nativeTokenDestinationAddress,
            gateway.promptDestinationAddress,
            _id,
            msg.value,
            _promptValue,
            _data
        );

        emit WayfinderInvoked(
            _msgSender(),
            gateway.nativeTokenDestinationAddress,
            gateway.promptDestinationAddress,
            _id,
            msg.value,
            _promptValue,
            _data
        );
    }

    /**
     * @notice Allow an address with ADMIN_ROLE to add a handler contract for invokeWayfinder
     * @dev additional handler contracts will be added to support new use cases, existing handler contracts can never be
     *      deleted nor replaced
     * @param _contractAddress - The address of the new invokeWayfinder handler contract to be registered
     * @param _nativeTokenDestinationAddress - The address to which MATIC is collected
     * @param _promptDestinationAddress - The address to which PROMPT is collected
     */
    function addWayfinderHandlerContract(
        address _contractAddress,
        address _nativeTokenDestinationAddress,
        address _promptDestinationAddress
    ) public onlyRole(INVOKE_WAYFINDER_CONFIGURATION_ROLE) {
        require(
            _contractAddress != address(0) &&
                _nativeTokenDestinationAddress != address(0) &&
                _promptDestinationAddress != address(0),
            "Destination addresses cannot be 0x0"
        );
        require(
            address(
                wayfinderGateways[_contractAddress].invokeWayfinderHandler
            ) == address(0),
            "Can't overwrite existing gateway"
        );

        wayfinderGateways[_contractAddress] = WayfinderGateway({
            nativeTokenDestinationAddress: _nativeTokenDestinationAddress,
            promptDestinationAddress: _promptDestinationAddress,
            invokeWayfinderHandler: InvokeWayfinderHandler(_contractAddress)
        });
        emit WayfinderGatewayRegistered(
            _contractAddress,
            _nativeTokenDestinationAddress,
            _promptDestinationAddress
        );
    }

    /**
     * @dev Revokes `role` from the calling account.
     *
     * Preventing renouncing role.
     */
    function renounceRole(bytes32, address) public virtual override {
        revert("Cannot renounce role");
    }

    /**
     * @dev Revokes `role` from `account`.
     *
     * If `account` had been granted `role`, emits a {RoleRevoked} event.
     *
     * Requirements:
     *
     * - the caller must have ``role``'s admin role.
     * - the caller must not be the account
     */
    function revokeRole(
        bytes32 role,
        address account
    ) public virtual override onlyRole(getRoleAdmin(role)) {
        require(account != _msgSender(), "Cannot revoke role from self");
        _revokeRole(role, account);
    }

    /**
     * @dev Leaves the contract without owner. It will not be possible to call
     * `onlyOwner` functions. Can only be called by the current owner.
     *
     * NOTE: Renouncing ownership will leave the contract without an owner,
     * thereby disabling any functionality that is only available to the owner.
     */
    function renounceOwnership() public virtual override onlyOwner {
        revert("Cannot renounce role");
    }
}
