// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.33;

enum ActionKind {
    ETH_TRANSFER,
    ERC20_TRANSFER,
    CALL,
    UPGRADE
}

struct Action {
    ActionKind kind;
    address target;
    uint256 value;
    bytes data;
}
