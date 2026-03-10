pragma solidity ^0.8.33;

import {IERC20} from "../interfaces/IERC20.sol";
import {AresMerkleProof} from "../libraries/AresMerkleProof.sol";
import {AresHash} from "../libraries/AresHash.sol";

contract AresRewardsMerkle {
    mapping(uint256 => bytes32) public rootByEpoch;
    mapping(uint256 => address) public tokenByEpoch;
    mapping(uint256 => mapping(uint256 => uint256)) private claimedWord;
    mapping(uint256 => bool) public epochLocked;

    uint256 public currentEpoch;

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
        require(!isSealed && msg.sender == bootstrap, "only bootstrap");
    }

    function _onlyTimelock() private view {
        require(msg.sender == timelock, "only timelock");
    }

    function seal() external onlyBootstrap {
        isSealed = true;
        bootstrap = address(0);
    }

    function setEpochRoot(uint256 epoch, address token, bytes32 root) external onlyTimelock {
        require(epoch == currentEpoch + 1, "bad epoch");
        require(token != address(0), "zero token");
        require(root != bytes32(0), "zero root");

        currentEpoch = epoch;
        rootByEpoch[epoch] = root;
        tokenByEpoch[epoch] = token;
    }

    function isClaimed(uint256 epoch, uint256 index) public view returns (bool) {
        uint256 wordIndex = index / 256;
        uint256 bitIndex = index % 256;
        uint256 word = claimedWord[epoch][wordIndex];
        uint256 mask = uint256(1) << bitIndex;
        return word & mask != 0;
    }

    function claim(uint256 epoch, uint256 index, address account, uint256 amount, bytes32[] calldata proof) external {
        require(account != address(0), "zero account");
        require(!isClaimed(epoch, index), "already claimed");

        bytes32 root = rootByEpoch[epoch];
        require(root != bytes32(0), "no root");

        bytes32 leaf = AresHash.keccak(abi.encodePacked(epoch, index, account, amount));
        require(AresMerkleProof.verify(proof, root, leaf), "bad proof");

        uint256 wordIndex = index / 256;
        uint256 bitIndex = index % 256;
        uint256 mask = uint256(1) << bitIndex;
        claimedWord[epoch][wordIndex] = claimedWord[epoch][wordIndex] | mask;
        epochLocked[epoch] = true;

        require(IERC20(tokenByEpoch[epoch]).transfer(account, amount), "zero transfer");
    }

    function sweep(address token, address to, uint256 amount) external onlyTimelock {
        require(IERC20(token).transfer(to, amount), "zero sweep");
    }
}
