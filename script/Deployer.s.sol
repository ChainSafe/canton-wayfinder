// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {PromptToken} from "../src/PromptToken.sol";
import {CantonBridge} from "../src/CantonBridge.sol";

contract DeployScript is Script {
    function run() public {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address relayer = vm.envAddress("RELAYER_ADDRESS");
        address user = vm.envAddress("USER");

        vm.startBroadcast(deployerPrivateKey);

        // Deploy PromptToken
        PromptToken token = new PromptToken(address(0));
        token.transfer(user, 50 ether);

        // Deploy bridge
        CantonBridge bridge = new CantonBridge(
            relayer,
            1_000_000 ether, // maxTransferAmount
            0.001 ether // minTransferAmount
        );

        console.log("PromptToken deployed to:", address(token));
        console.log("CantonBridge deployed to:", address(bridge));
        console.log("Relayer address:", relayer);

        vm.stopBroadcast();
    }
}
