pragma solidity ^0.8.33;

import {Action, ActionKind} from "../interfaces/IAresTypes.sol";
import {IERC20} from "../interfaces/IERC20.sol";

contract AresGuardRail {
    mapping(address => bool) public isTargetAllowed;
    mapping(address => mapping(bytes4 => bool)) public isSelectorAllowed;
    mapping(address => uint256) public dailyLimit;
    mapping(address => mapping(uint256 => uint256)) public dailySpent;

    address public timelock;
    address public bootstrap;
    bool public isSealed;

    constructor(address bootstrap_, address timelock_) {
        require(bootstrap_ != address(0), "zero boot");
        require(timelock_ != address(0), "zero timelock");
        bootstrap = bootstrap_;
        timelock = timelock_;
    }

    modifier onlyBootstrap() {
        _onlyBootstrap();
        _;
    }

    modifier onlyTimelock() {
        _onlyTimelock();
        _;
    }

    function _onlyBootstrap() private view {
        require(!isSealed && msg.sender == bootstrap, "only boot");
    }

    function _onlyTimelock() private view {
        require(msg.sender == timelock, "only timelock");
    }

    function seal() external onlyBootstrap {
        isSealed = true;
        bootstrap = address(0);
    }

    function setTargetAllowed(address target, bool allowed) external onlyTimelock {
        isTargetAllowed[target] = allowed;
    }

    function setSelectorAllowed(address target, bytes4 selector, bool allowed) external onlyTimelock {
        isSelectorAllowed[target][selector] = allowed;
    }

    function setDailyLimit(address asset, uint256 limit) external onlyTimelock {
        dailyLimit[asset] = limit;
    }

    function preExecute(Action calldata action) external onlyTimelock {
        if (action.kind == ActionKind.ETH_TRANSFER) {
            _spend(address(0), action.value);
            return;
        }

        if (action.kind == ActionKind.ERC20_TRANSFER) {
            require(action.data.length == 68, "error erc20 call");
            bytes4 transferSelector = _selector(action.data);
            require(transferSelector == IERC20.transfer.selector, "error selector");
            (, uint256 amount) = abi.decode(action.data[4:], (address, uint256));
            require(isTargetAllowed[action.target], "token not allowed ");
            require(isSelectorAllowed[action.target][transferSelector], "selector not allowed");
            _spend(action.target, amount);
            return;
        }

        if (action.kind == ActionKind.UPGRADE) {
            require(action.data.length >= 4, "no selector");
            bytes4 upgradeSelector = _selector(action.data);
            require(upgradeSelector == 0x3659cfe6, "error selector");
            require(isTargetAllowed[action.target], "target not allowed");
            require(isSelectorAllowed[action.target][upgradeSelector], "selector not allowed");
            return;
        }

        require(action.kind == ActionKind.CALL, "error kind");

        require(isTargetAllowed[action.target], "target not allowed");
        require(action.data.length >= 4, "no selector");
        bytes4 callSelector = _selector(action.data);
        require(isSelectorAllowed[action.target][callSelector], "selector not allowed");
        if (action.value != 0) {
            _spend(address(0), action.value);
        }
    }

    function _selector(bytes calldata data) internal pure returns (bytes4 selector) {
        bytes memory copied = data;
        assembly {
            selector := mload(add(copied, 0x20))
        }
    }

    function _spend(address asset, uint256 amount) internal {
        uint256 limit = dailyLimit[asset];
        require(limit != 0, "token not allowed");
        uint256 day = block.timestamp / 1 days;
        uint256 spent = dailySpent[asset][day];
        uint256 next = spent + amount;
        require(next <= limit, "daily limit exceeded");
        dailySpent[asset][day] = next;
    }
}
