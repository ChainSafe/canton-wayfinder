// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/CantonBridge.sol";
import "./mocks/MockERC20.sol";
import "./mocks/MockFeeOnTransferToken.sol";

contract CantonBridgeTest is Test {
    CantonBridge public bridge;
    MockERC20 public token;
    MockERC20 public unmappedToken;

    address public owner;
    address public relayer;
    address public user;
    address public recipient;

    bytes32 constant CANTON_TOKEN_ID = keccak256("CANTON_TOKEN_ID");
    bytes32 constant CANTON_RECIPIENT = bytes32(uint256(123));
    bytes32 constant CANTON_TX_HASH = keccak256("canton_tx");

    uint256 constant INITIAL_SUPPLY = 1_000_000 ether;
    uint256 constant MAX_AMOUNT = 10_000 ether;
    uint256 constant MIN_AMOUNT = 1 ether;

    event DepositToCanton(
        address indexed token, address indexed sender, bytes32 indexed cantonRecipient, uint256 amount, uint256 nonce
    );

    event WithdrawFromCanton(
        address indexed token, address indexed recipient, uint256 amount, uint256 nonce, bytes32 cantonTxHash
    );

    event TokenMappingAdded(address indexed ethereumToken, bytes32 indexed cantonTokenId);

    event TokenMappingRemoved(address indexed ethereumToken);

    event RelayerUpdated(address indexed oldRelayer, address indexed newRelayer);

    event BridgeLimitsUpdated(uint256 maxTransferAmount, uint256 minTransferAmount);

    event EmergencyWithdraw(address indexed token, address indexed to, uint256 amount);

    function setUp() public {
        owner = address(this);
        relayer = makeAddr("relayer");
        user = makeAddr("user");
        recipient = makeAddr("recipient");

        token = new MockERC20("MockToken", "MTK", 18);
        unmappedToken = new MockERC20("UnmappedToken", "UMT", 18);

        token.mint(user, INITIAL_SUPPLY);

        bridge = new CantonBridge(relayer, MAX_AMOUNT, MIN_AMOUNT);
        bridge.addTokenMapping(address(token), CANTON_TOKEN_ID);
    }

    // ============ Constructor Tests ============

    function test_Constructor_SetsInitialValuesCorrectly() public view {
        assertEq(bridge.relayer(), relayer);
        assertEq(bridge.maxTransferAmount(), MAX_AMOUNT);
        assertEq(bridge.minTransferAmount(), MIN_AMOUNT);
        assertEq(bridge.depositNonce(), 0);
        assertEq(bridge.owner(), owner);
    }

    function test_Constructor_RevertOnZeroRelayer() public {
        vm.expectRevert("Invalid relayer address");
        new CantonBridge(address(0), MAX_AMOUNT, MIN_AMOUNT);
    }

    function test_Constructor_RevertOnInvalidLimits() public {
        vm.expectRevert("Invalid limits");
        new CantonBridge(relayer, MIN_AMOUNT, MAX_AMOUNT);

        vm.expectRevert("Invalid limits");
        new CantonBridge(relayer, MAX_AMOUNT, MAX_AMOUNT);
    }

    // ============ Token Mapping Tests ============

    function test_AddTokenMapping_Success() public {
        MockERC20 newToken = new MockERC20("NewToken", "NTK", 18);
        bytes32 newCantonId = keccak256("NEW_CANTON_ID");

        vm.expectEmit(true, true, false, false);
        emit TokenMappingAdded(address(newToken), newCantonId);

        bridge.addTokenMapping(address(newToken), newCantonId);

        assertEq(bridge.ethereumToCantonToken(address(newToken)), newCantonId);
        assertEq(bridge.cantonToEthereumToken(newCantonId), address(newToken));
    }

    function test_AddTokenMapping_RevertIfNotOwner() public {
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.addTokenMapping(address(unmappedToken), keccak256("ID"));
    }

    function test_AddTokenMapping_RevertOnZeroToken() public {
        vm.expectRevert("Invalid token address");
        bridge.addTokenMapping(address(0), keccak256("ID"));
    }

    function test_AddTokenMapping_RevertOnZeroCantonTokenId() public {
        vm.expectRevert("Invalid Canton token ID");
        bridge.addTokenMapping(address(unmappedToken), bytes32(0));
    }

    function test_AddTokenMapping_RevertOnAlreadyMappedToken() public {
        vm.expectRevert("Token already mapped");
        bridge.addTokenMapping(address(token), keccak256("DIFFERENT_ID"));
    }

    function test_AddTokenMapping_RevertOnAlreadyMappedCantonToken() public {
        MockERC20 newToken = new MockERC20("NewToken", "NTK", 18);
        vm.expectRevert("Canton token already mapped");
        bridge.addTokenMapping(address(newToken), CANTON_TOKEN_ID);
    }

    function test_RemoveTokenMapping_Success() public {
        vm.expectEmit(true, false, false, false);
        emit TokenMappingRemoved(address(token));

        bridge.removeTokenMapping(address(token));

        assertEq(bridge.ethereumToCantonToken(address(token)), bytes32(0));
        assertEq(bridge.cantonToEthereumToken(CANTON_TOKEN_ID), address(0));
    }

    function test_RemoveTokenMapping_RevertIfNotOwner() public {
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.removeTokenMapping(address(token));
    }

    function test_RemoveTokenMapping_RevertIfNotMapped() public {
        vm.expectRevert("Token not mapped");
        bridge.removeTokenMapping(address(unmappedToken));
    }

    // ============ Deposit to Canton Tests ============

    function test_DepositToCanton_Success() public {
        uint256 amount = 100 ether;

        vm.startPrank(user);
        token.approve(address(bridge), amount);

        uint256 userBalanceBefore = token.balanceOf(user);
        uint256 bridgeBalanceBefore = token.balanceOf(address(bridge));
        uint256 nonceBefore = bridge.depositNonce();

        vm.expectEmit(true, true, true, true);
        emit DepositToCanton(address(token), user, CANTON_RECIPIENT, amount, nonceBefore);

        bridge.depositToCanton(address(token), amount, CANTON_RECIPIENT);
        vm.stopPrank();

        assertEq(token.balanceOf(user), userBalanceBefore - amount);
        assertEq(token.balanceOf(address(bridge)), bridgeBalanceBefore + amount);
        assertEq(bridge.depositNonce(), nonceBefore + 1);
    }

    function test_DepositToCanton_SuccessAtMinAmount() public {
        vm.startPrank(user);
        token.approve(address(bridge), MIN_AMOUNT);
        bridge.depositToCanton(address(token), MIN_AMOUNT, CANTON_RECIPIENT);
        vm.stopPrank();

        assertEq(token.balanceOf(address(bridge)), MIN_AMOUNT);
    }

    function test_DepositToCanton_SuccessAtMaxAmount() public {
        vm.startPrank(user);
        token.approve(address(bridge), MAX_AMOUNT);
        bridge.depositToCanton(address(token), MAX_AMOUNT, CANTON_RECIPIENT);
        vm.stopPrank();

        assertEq(token.balanceOf(address(bridge)), MAX_AMOUNT);
    }

    function test_DepositToCanton_MultipleDepositsIncrementNonce() public {
        uint256 amount = 100 ether;

        vm.startPrank(user);
        token.approve(address(bridge), amount * 3);

        bridge.depositToCanton(address(token), amount, CANTON_RECIPIENT);
        assertEq(bridge.depositNonce(), 1);

        bridge.depositToCanton(address(token), amount, CANTON_RECIPIENT);
        assertEq(bridge.depositNonce(), 2);

        bridge.depositToCanton(address(token), amount, CANTON_RECIPIENT);
        assertEq(bridge.depositNonce(), 3);

        vm.stopPrank();

        assertEq(token.balanceOf(address(bridge)), amount * 3);
    }

    function test_DepositToCanton_RevertOnZeroToken() public {
        vm.prank(user);
        vm.expectRevert("Invalid token address");
        bridge.depositToCanton(address(0), 100 ether, CANTON_RECIPIENT);
    }

    function test_DepositToCanton_RevertOnAmountBelowMin() public {
        vm.prank(user);
        vm.expectRevert("Amount below minimum");
        bridge.depositToCanton(address(token), MIN_AMOUNT - 1, CANTON_RECIPIENT);
    }

    function test_DepositToCanton_RevertOnAmountAboveMax() public {
        vm.prank(user);
        vm.expectRevert("Amount exceeds maximum");
        bridge.depositToCanton(address(token), MAX_AMOUNT + 1, CANTON_RECIPIENT);
    }

    function test_DepositToCanton_RevertOnZeroCantonRecipient() public {
        vm.prank(user);
        vm.expectRevert("Invalid Canton recipient");
        bridge.depositToCanton(address(token), 100 ether, bytes32(0));
    }

    function test_DepositToCanton_RevertOnUnsupportedToken() public {
        vm.prank(user);
        vm.expectRevert("Token not supported");
        bridge.depositToCanton(address(unmappedToken), 100 ether, CANTON_RECIPIENT);
    }

    function test_DepositToCanton_RevertOnInsufficientAllowance() public {
        vm.prank(user);
        vm.expectRevert();
        bridge.depositToCanton(address(token), 100 ether, CANTON_RECIPIENT);
    }

    function test_DepositToCanton_RevertWhenPaused() public {
        bridge.pause();

        vm.startPrank(user);
        token.approve(address(bridge), 100 ether);
        vm.expectRevert(abi.encodeWithSignature("EnforcedPause()"));
        bridge.depositToCanton(address(token), 100 ether, CANTON_RECIPIENT);
        vm.stopPrank();
    }

    function test_DepositToCanton_RevertOnFeeOnTransferToken() public {
        MockFeeOnTransferToken feeToken = new MockFeeOnTransferToken("FeeToken", "FTK", 18, 5);
        feeToken.mint(user, INITIAL_SUPPLY);

        bytes32 feeTokenCantonId = keccak256("FEE_TOKEN_CANTON_ID");
        bridge.addTokenMapping(address(feeToken), feeTokenCantonId);

        vm.startPrank(user);
        feeToken.approve(address(bridge), 100 ether);
        vm.expectRevert("Fee-on-transfer tokens not supported");
        bridge.depositToCanton(address(feeToken), 100 ether, CANTON_RECIPIENT);
        vm.stopPrank();
    }

    // ============ Withdraw from Canton Tests ============

    function _fundBridge(uint256 amount) internal {
        vm.startPrank(user);
        token.approve(address(bridge), amount);
        bridge.depositToCanton(address(token), amount, CANTON_RECIPIENT);
        vm.stopPrank();
    }

    function test_WithdrawFromCanton_Success() public {
        uint256 amount = 100 ether;
        _fundBridge(amount);

        uint256 recipientBalanceBefore = token.balanceOf(recipient);
        uint256 bridgeBalanceBefore = token.balanceOf(address(bridge));

        vm.expectEmit(true, true, false, true);
        emit WithdrawFromCanton(address(token), recipient, amount, 1, CANTON_TX_HASH);

        vm.prank(relayer);
        bridge.withdrawFromCanton(address(token), recipient, amount, 1, CANTON_TX_HASH);

        assertEq(token.balanceOf(recipient), recipientBalanceBefore + amount);
        assertEq(token.balanceOf(address(bridge)), bridgeBalanceBefore - amount);
        assertTrue(bridge.processedCantonTxs(CANTON_TX_HASH));
    }

    function test_WithdrawFromCanton_SuccessAtMinAmount() public {
        _fundBridge(MIN_AMOUNT);

        vm.prank(relayer);
        bridge.withdrawFromCanton(address(token), recipient, MIN_AMOUNT, 1, CANTON_TX_HASH);

        assertEq(token.balanceOf(recipient), MIN_AMOUNT);
    }

    function test_WithdrawFromCanton_SuccessAtMaxAmount() public {
        _fundBridge(MAX_AMOUNT);

        vm.prank(relayer);
        bridge.withdrawFromCanton(address(token), recipient, MAX_AMOUNT, 1, CANTON_TX_HASH);

        assertEq(token.balanceOf(recipient), MAX_AMOUNT);
    }

    function test_WithdrawFromCanton_MultipleDifferentCantonTxHashes() public {
        uint256 amount = 100 ether;
        _fundBridge(amount * 2);

        bytes32 hash1 = keccak256("hash1");
        bytes32 hash2 = keccak256("hash2");

        vm.startPrank(relayer);
        bridge.withdrawFromCanton(address(token), recipient, amount, 1, hash1);
        bridge.withdrawFromCanton(address(token), recipient, amount, 2, hash2);
        vm.stopPrank();

        assertTrue(bridge.processedCantonTxs(hash1));
        assertTrue(bridge.processedCantonTxs(hash2));
        assertEq(token.balanceOf(recipient), amount * 2);
    }

    function test_WithdrawFromCanton_RevertIfNotRelayer() public {
        _fundBridge(100 ether);

        vm.prank(user);
        vm.expectRevert("Only relayer can call");
        bridge.withdrawFromCanton(address(token), recipient, 100 ether, 1, CANTON_TX_HASH);
    }

    function test_WithdrawFromCanton_RevertOnZeroToken() public {
        vm.prank(relayer);
        vm.expectRevert("Invalid token address");
        bridge.withdrawFromCanton(address(0), recipient, 100 ether, 1, CANTON_TX_HASH);
    }

    function test_WithdrawFromCanton_RevertOnZeroRecipient() public {
        vm.prank(relayer);
        vm.expectRevert("Invalid recipient");
        bridge.withdrawFromCanton(address(token), address(0), 100 ether, 1, CANTON_TX_HASH);
    }

    function test_WithdrawFromCanton_RevertOnAmountBelowMin() public {
        vm.prank(relayer);
        vm.expectRevert("Amount below minimum");
        bridge.withdrawFromCanton(address(token), recipient, MIN_AMOUNT - 1, 1, CANTON_TX_HASH);
    }

    function test_WithdrawFromCanton_RevertOnAmountAboveMax() public {
        vm.prank(relayer);
        vm.expectRevert("Amount exceeds maximum");
        bridge.withdrawFromCanton(address(token), recipient, MAX_AMOUNT + 1, 1, CANTON_TX_HASH);
    }

    function test_WithdrawFromCanton_RevertOnZeroCantonTxHash() public {
        vm.prank(relayer);
        vm.expectRevert("Invalid Canton tx hash");
        bridge.withdrawFromCanton(address(token), recipient, 100 ether, 1, bytes32(0));
    }

    function test_WithdrawFromCanton_RevertOnAlreadyProcessedTx() public {
        _fundBridge(200 ether);

        vm.startPrank(relayer);
        bridge.withdrawFromCanton(address(token), recipient, 100 ether, 1, CANTON_TX_HASH);

        vm.expectRevert("Already processed");
        bridge.withdrawFromCanton(address(token), recipient, 100 ether, 2, CANTON_TX_HASH);
        vm.stopPrank();
    }

    function test_WithdrawFromCanton_RevertOnUnsupportedToken() public {
        vm.prank(relayer);
        vm.expectRevert("Token not supported");
        bridge.withdrawFromCanton(address(unmappedToken), recipient, 100 ether, 1, CANTON_TX_HASH);
    }

    function test_WithdrawFromCanton_RevertOnInsufficientBridgeBalance() public {
        vm.prank(relayer);
        vm.expectRevert();
        bridge.withdrawFromCanton(address(token), recipient, 100 ether, 1, CANTON_TX_HASH);
    }

    function test_WithdrawFromCanton_RevertWhenPaused() public {
        _fundBridge(100 ether);
        bridge.pause();

        vm.prank(relayer);
        vm.expectRevert(abi.encodeWithSignature("EnforcedPause()"));
        bridge.withdrawFromCanton(address(token), recipient, 100 ether, 1, CANTON_TX_HASH);
    }

    // ============ Relayer Management Tests ============

    function test_UpdateRelayer_Success() public {
        address newRelayer = makeAddr("newRelayer");

        vm.expectEmit(true, true, false, false);
        emit RelayerUpdated(relayer, newRelayer);

        bridge.updateRelayer(newRelayer);

        assertEq(bridge.relayer(), newRelayer);
    }

    function test_UpdateRelayer_RevertIfNotOwner() public {
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.updateRelayer(makeAddr("newRelayer"));
    }

    function test_UpdateRelayer_RevertOnZeroAddress() public {
        vm.expectRevert("Invalid relayer address");
        bridge.updateRelayer(address(0));
    }

    function test_WithdrawFromCanton_UsesUpdatedRelayer() public {
        _fundBridge(100 ether);
        address newRelayer = makeAddr("newRelayer");
        bridge.updateRelayer(newRelayer);

        vm.prank(relayer);
        vm.expectRevert("Only relayer can call");
        bridge.withdrawFromCanton(address(token), recipient, 100 ether, 1, CANTON_TX_HASH);

        vm.prank(newRelayer);
        bridge.withdrawFromCanton(address(token), recipient, 100 ether, 1, CANTON_TX_HASH);

        assertEq(token.balanceOf(recipient), 100 ether);
    }

    // ============ Limits Management Tests ============

    function test_UpdateLimits_Success() public {
        uint256 newMax = 50_000 ether;
        uint256 newMin = 10 ether;

        vm.expectEmit(false, false, false, true);
        emit BridgeLimitsUpdated(newMax, newMin);

        bridge.updateLimits(newMax, newMin);

        assertEq(bridge.maxTransferAmount(), newMax);
        assertEq(bridge.minTransferAmount(), newMin);
    }

    function test_UpdateLimits_RevertIfNotOwner() public {
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.updateLimits(50_000 ether, 10 ether);
    }

    function test_UpdateLimits_RevertOnInvalidLimits() public {
        vm.expectRevert("Invalid limits");
        bridge.updateLimits(MIN_AMOUNT, MAX_AMOUNT);

        vm.expectRevert("Invalid limits");
        bridge.updateLimits(100 ether, 100 ether);
    }

    function test_UpdateLimits_AffectsDeposits() public {
        bridge.updateLimits(200 ether, 50 ether);

        vm.startPrank(user);
        token.approve(address(bridge), 300 ether);

        vm.expectRevert("Amount below minimum");
        bridge.depositToCanton(address(token), 49 ether, CANTON_RECIPIENT);

        vm.expectRevert("Amount exceeds maximum");
        bridge.depositToCanton(address(token), 201 ether, CANTON_RECIPIENT);

        bridge.depositToCanton(address(token), 100 ether, CANTON_RECIPIENT);
        vm.stopPrank();

        assertEq(token.balanceOf(address(bridge)), 100 ether);
    }

    // ============ Pause/Unpause Tests ============

    function test_Pause_OnlyOwner() public {
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.pause();
    }

    function test_Unpause_OnlyOwner() public {
        bridge.pause();

        vm.prank(user);
        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.unpause();
    }

    function test_PauseAndUnpause_WorksCorrectly() public {
        assertFalse(bridge.paused());

        bridge.pause();
        assertTrue(bridge.paused());

        bridge.unpause();
        assertFalse(bridge.paused());
    }

    // ============ Emergency Withdraw Tests ============

    function test_EmergencyWithdraw_SuccessWhenPaused() public {
        _fundBridge(100 ether);
        bridge.pause();

        uint256 ownerBalanceBefore = token.balanceOf(owner);
        uint256 bridgeBalanceBefore = token.balanceOf(address(bridge));

        vm.expectEmit(true, true, false, true);
        emit EmergencyWithdraw(address(token), owner, 100 ether);

        bridge.emergencyWithdraw(address(token), 100 ether);

        assertEq(token.balanceOf(owner), ownerBalanceBefore + 100 ether);
        assertEq(token.balanceOf(address(bridge)), bridgeBalanceBefore - 100 ether);
    }

    function test_EmergencyWithdraw_RevertIfNotOwner() public {
        _fundBridge(100 ether);
        bridge.pause();

        vm.prank(user);
        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.emergencyWithdraw(address(token), 100 ether);
    }

    function test_EmergencyWithdraw_RevertWhenNotPaused() public {
        _fundBridge(100 ether);

        vm.expectRevert(abi.encodeWithSignature("ExpectedPause()"));
        bridge.emergencyWithdraw(address(token), 100 ether);
    }

    function test_EmergencyWithdraw_RevertOnInsufficientBalance() public {
        bridge.pause();

        vm.expectRevert();
        bridge.emergencyWithdraw(address(token), 100 ether);
    }

    // ============ View Function Tests ============

    function test_GetBridgeBalance_ReturnsCorrectBalance() public {
        assertEq(bridge.getBridgeBalance(address(token)), 0);

        _fundBridge(100 ether);

        assertEq(bridge.getBridgeBalance(address(token)), 100 ether);
        assertEq(bridge.getBridgeBalance(address(token)), token.balanceOf(address(bridge)));
    }

    function test_GetBridgeBalance_ZeroForUnusedToken() public view {
        assertEq(bridge.getBridgeBalance(address(unmappedToken)), 0);
    }

    // ============ Fuzz Tests ============

    function testFuzz_DepositToCanton_WithinLimits(uint256 amount) public {
        vm.assume(amount >= MIN_AMOUNT && amount <= MAX_AMOUNT);
        vm.assume(amount <= INITIAL_SUPPLY);

        vm.startPrank(user);
        token.approve(address(bridge), amount);

        uint256 nonceBefore = bridge.depositNonce();
        bridge.depositToCanton(address(token), amount, CANTON_RECIPIENT);
        vm.stopPrank();

        assertEq(token.balanceOf(address(bridge)), amount);
        assertEq(bridge.depositNonce(), nonceBefore + 1);
    }

    function testFuzz_WithdrawFromCanton_WithinLimits(uint256 amount, bytes32 txHash) public {
        vm.assume(amount >= MIN_AMOUNT && amount <= MAX_AMOUNT);
        vm.assume(txHash != bytes32(0));

        _fundBridge(amount);

        vm.prank(relayer);
        bridge.withdrawFromCanton(address(token), recipient, amount, 1, txHash);

        assertEq(token.balanceOf(recipient), amount);
        assertTrue(bridge.processedCantonTxs(txHash));
    }

    function testFuzz_UpdateLimits_ValidLimits(uint256 maxAmount, uint256 minAmount) public {
        vm.assume(maxAmount > minAmount);
        vm.assume(maxAmount < type(uint256).max);

        bridge.updateLimits(maxAmount, minAmount);

        assertEq(bridge.maxTransferAmount(), maxAmount);
        assertEq(bridge.minTransferAmount(), minAmount);
    }

    // ============ Replay Protection Tests ============

    function test_ReplayProtection_ProcessedOnlyOnSuccess() public {
        assertFalse(bridge.processedCantonTxs(CANTON_TX_HASH));

        vm.prank(relayer);
        vm.expectRevert();
        bridge.withdrawFromCanton(address(token), recipient, 100 ether, 1, CANTON_TX_HASH);

        assertFalse(bridge.processedCantonTxs(CANTON_TX_HASH));
    }

    // ============ Access Control Summary Tests ============

    function test_OnlyOwnerFunctions_RevertForNonOwner() public {
        vm.startPrank(user);

        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.addTokenMapping(address(unmappedToken), keccak256("ID"));

        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.removeTokenMapping(address(token));

        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.updateRelayer(makeAddr("newRelayer"));

        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.updateLimits(100 ether, 1 ether);

        vm.expectRevert(abi.encodeWithSignature("OwnableUnauthorizedAccount(address)", user));
        bridge.pause();

        vm.stopPrank();
    }
}
