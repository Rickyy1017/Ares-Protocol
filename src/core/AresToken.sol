// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.33;

import {IERC20Metadata} from "../interfaces/IERC20Metadata.sol";

contract AresToken is IERC20Metadata {
    string public override name;
    string public override symbol;
    uint8 public override decimals;

    uint256 public override totalSupply;
    mapping(address => uint256) public override balanceOf;
    mapping(address => mapping(address => uint256)) public override allowance;

    address public timelock;

    constructor(address timelock_, string memory name_, string memory symbol_, uint8 decimals_) {
        require(timelock_ != address(0), "address zero time lolc");
        timelock = timelock_;
        name = name_;
        symbol = symbol_;
        decimals = decimals_;
    }

    modifier onlyTimelock() {
        require(msg.sender == timelock, "only timelock");
        _;
    }

    function mint(address to, uint256 value) external onlyTimelock returns (bool) {
        require(to != address(0), "minting to address zero");
        totalSupply += value;
        balanceOf[to] += value;
        emit Transfer(address(0), to, value);
        return true;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _transfer(msg.sender, to, value);
        return true;
    }

    function approve(address spender, uint256 value) external override returns (bool) {
        allowance[msg.sender][spender] = value;
        emit Approval(msg.sender, spender, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        require(allowed >= value, "allowance too low");
        if (allowed != type(uint256).max) {
            allowance[from][msg.sender] = allowed - value;
        }
        _transfer(from, to, value);
        return true;
    }

    function _transfer(address from, address to, uint256 value) private {
        require(to != address(0), "transfer to address zero");
        uint256 bal = balanceOf[from];
        require(bal >= value, "insufficient balance");
        balanceOf[from] = bal - value;
        balanceOf[to] += value;
        emit Transfer(from, to, value);
    }
}
