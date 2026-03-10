pragma solidity ^0.8.13;

abstract contract AresReentrancyGuard {
    uint256 private aresReentrancyStatus;

    constructor() {
        aresReentrancyStatus = 1;
    }

    modifier nonReentrant() {
        _aresEnter();
        _;
        _aresExit();
    }

    function _aresEnter() private {
        require(aresReentrancyStatus == 1, "reentrancy ");
        aresReentrancyStatus = 2;
    }

    function _aresExit() private {
        aresReentrancyStatus = 1;
    }
}
