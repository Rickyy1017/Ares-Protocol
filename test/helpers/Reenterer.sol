pragma solidity ^0.8.33;

import {AresTimelock} from "../../src/core/AresTimelock.sol";

contract Reenterer {
    AresTimelock public timelock;
    bytes32 public proposalId;
    uint256 public actionIndex;

    constructor(AresTimelock timelock_) {
        timelock = timelock_;
    }

    function arm(bytes32 proposalId_, uint256 actionIndex_) external {
        proposalId = proposalId_;
        actionIndex = actionIndex_;
    }

    function attack() external {
        timelock.execute(proposalId, actionIndex);
    }
}
