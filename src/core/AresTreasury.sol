// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.33;

import {AresReentrancyGuard} from "../libraries/AresReentrancyGuard.sol";

contract AresTreasury is AresReentrancyGuard {
    address public timelock;

    constructor(address timelock_) {
        require(timelock_ != address(0), "timelock address zero");
        timelock = timelock_;
    }

    modifier onlyTimelock() {
        _onlyTimelock();
        _;
    }

    function _onlyTimelock() private view {
        require(msg.sender == timelock, "only timelock");
    }

    receive() external payable {}

    function execute(address target, uint256 value, bytes calldata data)
        external
        onlyTimelock
        nonReentrant
        returns (bytes memory)
    {
        (bool ok, bytes memory ret) = target.call{value: value}(data);
        require(ok, "call failed");
        return ret;
    }
}
