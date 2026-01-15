// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {PromptToken} from "../src/PromptToken.sol";
import {CantonBridge} from "../src/CantonBridge.sol";

contract DeployScript is Script {
    function run() public {
        uint256 deployerPrivateKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        address relayer = vm.envAddress("RELAYER_ADDRESS");

        vm.startBroadcast(deployerPrivateKey);

        // Deploy PromptToken
        PromptToken token = new PromptToken();

        // Deploy bridge
        CantonBridge bridge = new CantonBridge(
            relayer,
            1_000_000 ether, // maxTransferAmount
            0.001 ether // minTransferAmount
        );

        // Add token mapping so deposits work
        // Canton token ID can be any non-zero value for local testing
        bytes32 cantonTokenId = bytes32(uint256(1));
        bridge.addTokenMapping(address(token), cantonTokenId);

        console.log("PromptToken deployed to:", address(token));
        console.log("CantonBridge deployed to:", address(bridge));
        console.log("Relayer address:", relayer);
        console.log("Token mapping added for PromptToken");

        vm.stopBroadcast();
    }
}
