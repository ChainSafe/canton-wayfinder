// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/PromptToken.sol";
import "../src/interfaces/InvokeWayfinderHandler.sol";

contract MockWayfinderHandler is InvokeWayfinderHandler {
    bool public wasCalled;
    address public lastFrom;
    uint256 public lastId;
    uint256 public lastNativeValue;
    uint256 public lastPromptValue;
    bytes public lastData;

    receive() external payable {}

    function handleInvokeWayfinder(
        address _from,
        address,
        address,
        uint256 _id,
        uint256 _nativeTokenValue,
        uint256 _promptValue,
        bytes memory _data
    ) external override {
        wasCalled = true;
        lastFrom = _from;
        lastId = _id;
        lastNativeValue = _nativeTokenValue;
        lastPromptValue = _promptValue;
        lastData = _data;
    }
}

contract PromptTokenTest is Test {
    PromptToken public token;
    MockWayfinderHandler public handler;

    address public owner;
    address public user;
    address public nativeDestination;
    address public promptDestination;

    uint256 constant SUPPLY = 1_000_000_000_000_000_000_000_000_000;

    event WayfinderGatewayRegistered(
        address indexed contractAddress,
        address indexed nativeTokenDestinationAddress,
        address indexed promptDestinationAddress
    );

    event WayfinderInvoked(
        address indexed from,
        address indexed nativeTokenDestination,
        address indexed promptDestination,
        uint256 id,
        uint256 nativeTokenValue,
        uint256 promptValue,
        bytes data
    );

    function setUp() public {
        owner = address(this);
        user = makeAddr("user");
        nativeDestination = makeAddr("nativeDestination");
        promptDestination = makeAddr("promptDestination");

        token = new PromptToken();
        handler = new MockWayfinderHandler();

        token.addWayfinderHandlerContract(
            address(handler),
            nativeDestination,
            promptDestination
        );

        token.transfer(user, 10000 ether);
    }

    // ============ Constructor Tests ============

    function test_Constructor_SetsNameAndSymbol() public view {
        assertEq(token.name(), "Prompt");
        assertEq(token.symbol(), "PROMPT");
    }

    function test_Constructor_MintsTotalSupply() public view {
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_Constructor_GrantsAdminRole() public view {
        assertTrue(token.hasRole(token.INVOKE_WAYFINDER_CONFIGURATION_ROLE(), owner));
    }

    // ============ Add Wayfinder Handler Tests ============

    function test_AddWayfinderHandlerContract_Success() public {
        MockWayfinderHandler newHandler = new MockWayfinderHandler();
        address newNativeDest = makeAddr("newNativeDest");
        address newPromptDest = makeAddr("newPromptDest");

        vm.expectEmit(true, true, true, false);
        emit WayfinderGatewayRegistered(address(newHandler), newNativeDest, newPromptDest);

        token.addWayfinderHandlerContract(address(newHandler), newNativeDest, newPromptDest);

        (address nativeDest, address promptDest,) = token.wayfinderGateways(address(newHandler));
        assertEq(nativeDest, newNativeDest);
        assertEq(promptDest, newPromptDest);
    }

    function test_AddWayfinderHandlerContract_RevertIfNotAdmin() public {
        vm.prank(user);
        vm.expectRevert();
        token.addWayfinderHandlerContract(
            makeAddr("handler"),
            makeAddr("native"),
            makeAddr("prompt")
        );
    }

    function test_AddWayfinderHandlerContract_RevertOnZeroContractAddress() public {
        vm.expectRevert("Destination addresses cannot be 0x0");
        token.addWayfinderHandlerContract(address(0), nativeDestination, promptDestination);
    }

    function test_AddWayfinderHandlerContract_RevertOnZeroNativeDestination() public {
        MockWayfinderHandler newHandler = new MockWayfinderHandler();
        vm.expectRevert("Destination addresses cannot be 0x0");
        token.addWayfinderHandlerContract(address(newHandler), address(0), promptDestination);
    }

    function test_AddWayfinderHandlerContract_RevertOnZeroPromptDestination() public {
        MockWayfinderHandler newHandler = new MockWayfinderHandler();
        vm.expectRevert("Destination addresses cannot be 0x0");
        token.addWayfinderHandlerContract(address(newHandler), nativeDestination, address(0));
    }

    function test_AddWayfinderHandlerContract_RevertOnExistingGateway() public {
        vm.expectRevert("Can't overwrite existing gateway");
        token.addWayfinderHandlerContract(address(handler), nativeDestination, promptDestination);
    }

    // ============ Invoke Wayfinder Tests ============

    function test_InvokeWayfinder_SuccessWithPromptOnly() public {
        uint256 promptValue = 100 ether;
        uint256 id = 1;
        bytes memory data = abi.encode("test");

        uint256 userBalanceBefore = token.balanceOf(user);
        uint256 destBalanceBefore = token.balanceOf(promptDestination);

        vm.prank(user);
        token.invokeWayfinder(address(handler), id, promptValue, data);

        assertEq(token.balanceOf(user), userBalanceBefore - promptValue);
        assertEq(token.balanceOf(promptDestination), destBalanceBefore + promptValue);
        assertTrue(handler.wasCalled());
        assertEq(handler.lastFrom(), user);
        assertEq(handler.lastId(), id);
        assertEq(handler.lastPromptValue(), promptValue);
    }

    function test_InvokeWayfinder_SuccessWithNativeOnly() public {
        uint256 nativeValue = 1 ether;
        uint256 id = 1;
        bytes memory data = "";

        vm.deal(user, nativeValue);
        uint256 destBalanceBefore = nativeDestination.balance;

        vm.prank(user);
        token.invokeWayfinder{value: nativeValue}(address(handler), id, 0, data);

        assertEq(nativeDestination.balance, destBalanceBefore + nativeValue);
        assertTrue(handler.wasCalled());
        assertEq(handler.lastNativeValue(), nativeValue);
    }

    function test_InvokeWayfinder_SuccessWithBoth() public {
        uint256 promptValue = 100 ether;
        uint256 nativeValue = 1 ether;
        uint256 id = 42;
        bytes memory data = abi.encode("both");

        vm.deal(user, nativeValue);

        vm.prank(user);
        token.invokeWayfinder{value: nativeValue}(address(handler), id, promptValue, data);

        assertTrue(handler.wasCalled());
        assertEq(handler.lastNativeValue(), nativeValue);
        assertEq(handler.lastPromptValue(), promptValue);
    }

    function test_InvokeWayfinder_EmitsEvent() public {
        uint256 promptValue = 100 ether;
        uint256 id = 1;
        bytes memory data = "";

        vm.expectEmit(true, true, true, true);
        emit WayfinderInvoked(user, nativeDestination, promptDestination, id, 0, promptValue, data);

        vm.prank(user);
        token.invokeWayfinder(address(handler), id, promptValue, data);
    }

    function test_InvokeWayfinder_RevertOnZeroValue() public {
        vm.prank(user);
        vm.expectRevert("No msg.value or PROMPT");
        token.invokeWayfinder(address(handler), 1, 0, "");
    }

    function test_InvokeWayfinder_RevertOnInvalidHandler() public {
        vm.prank(user);
        vm.expectRevert("not a handler");
        token.invokeWayfinder(makeAddr("invalidHandler"), 1, 100 ether, "");
    }

    function test_InvokeWayfinder_RevertOnInsufficientBalance() public {
        address poorUser = makeAddr("poorUser");
        token.transfer(poorUser, 10 ether);

        vm.prank(poorUser);
        vm.expectRevert();
        token.invokeWayfinder(address(handler), 1, 100 ether, "");
    }

    // ============ Role Management Tests ============

    function test_RenounceRole_AlwaysReverts() public {
        bytes32 role = token.INVOKE_WAYFINDER_CONFIGURATION_ROLE();
        vm.prank(owner);
        vm.expectRevert("Cannot renounce role");
        token.renounceRole(role, owner);
    }

    function test_RevokeRole_RevertIfSelf() public {
        bytes32 role = token.INVOKE_WAYFINDER_CONFIGURATION_ROLE();
        vm.prank(owner);
        vm.expectRevert("Cannot revoke role from self");
        token.revokeRole(role, owner);
    }

    function test_RevokeRole_SuccessForOther() public {
        address admin2 = makeAddr("admin2");
        token.grantRole(token.INVOKE_WAYFINDER_CONFIGURATION_ROLE(), admin2);
        assertTrue(token.hasRole(token.INVOKE_WAYFINDER_CONFIGURATION_ROLE(), admin2));

        token.revokeRole(token.INVOKE_WAYFINDER_CONFIGURATION_ROLE(), admin2);
        assertFalse(token.hasRole(token.INVOKE_WAYFINDER_CONFIGURATION_ROLE(), admin2));
    }

    function test_GrantRole_Success() public {
        address newAdmin = makeAddr("newAdmin");
        assertFalse(token.hasRole(token.INVOKE_WAYFINDER_CONFIGURATION_ROLE(), newAdmin));

        token.grantRole(token.INVOKE_WAYFINDER_CONFIGURATION_ROLE(), newAdmin);

        assertTrue(token.hasRole(token.INVOKE_WAYFINDER_CONFIGURATION_ROLE(), newAdmin));
    }

    // ============ ERC20 Burnable Tests ============

    function test_Burn_Success() public {
        uint256 burnAmount = 100 ether;
        uint256 userBalanceBefore = token.balanceOf(user);
        uint256 supplyBefore = token.totalSupply();

        vm.prank(user);
        token.burn(burnAmount);

        assertEq(token.balanceOf(user), userBalanceBefore - burnAmount);
        assertEq(token.totalSupply(), supplyBefore - burnAmount);
    }

    function test_BurnFrom_Success() public {
        uint256 burnAmount = 100 ether;
        address burner = makeAddr("burner");

        vm.prank(user);
        token.approve(burner, burnAmount);

        uint256 userBalanceBefore = token.balanceOf(user);
        uint256 supplyBefore = token.totalSupply();

        vm.prank(burner);
        token.burnFrom(user, burnAmount);

        assertEq(token.balanceOf(user), userBalanceBefore - burnAmount);
        assertEq(token.totalSupply(), supplyBefore - burnAmount);
    }

    // ============ Fuzz Tests ============

    function testFuzz_InvokeWayfinder_VariousAmounts(uint256 promptValue) public {
        vm.assume(promptValue > 0 && promptValue <= token.balanceOf(user));

        vm.prank(user);
        token.invokeWayfinder(address(handler), 1, promptValue, "");

        assertTrue(handler.wasCalled());
        assertEq(handler.lastPromptValue(), promptValue);
    }
}
