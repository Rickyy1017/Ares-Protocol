pragma solidity ^0.8.33;

import {AresECDSA} from "../libraries/AresECDSA.sol";
import {AresEIP712} from "../libraries/AresEIP712.sol";
import {AresHash} from "../libraries/AresHash.sol";

contract AresApprovalCouncil {
    using AresECDSA for bytes32;

    bytes32 internal constant APPROVE_TYPEHASH =
        keccak256("Approve(bytes32 proposalId,uint256 deadline,uint256 nonce,address executor,address treasury)");

    string public constant NAME = "ARES Council";
    string public constant VERSION = "1";

    mapping(address => bool) public isApprover;
    mapping(bytes32 => uint256) public proposalNonces;

    uint256 public approverCount;
    uint256 public threshold;

    address public timelock;
    address public treasury;
    address public bootstrap;
    bool public isSealed;

    constructor(address bootstrap_, address timelock_, address treasury_, address[] memory approvers, uint256 threshold_) {
        require(bootstrap_ != address(0), "ARES_ZERO_BOOT");
        require(timelock_ != address(0), "ARES_ZERO_TIMELOCK");
        require(treasury_ != address(0), "ARES_ZERO_TREASURY");
        require(threshold_ > 0, "ARES_BAD_THRESHOLD");

        bootstrap = bootstrap_;
        timelock = timelock_;
        treasury = treasury_;
        threshold = threshold_;

        for (uint256 i = 0; i < approvers.length; i++) {
            _setApprover(approvers[i], true);
        }
        require(approverCount >= threshold, "ARES_THRESHOLD_GT_N");
    }

    modifier onlyBootstrap() {
        _onlyBootstrap();
        _;
    }

    modifier onlyTimelockSelf() {
        _onlyTimelockSelf();
        _;
    }

    function _onlyBootstrap() private view {
        require(!isSealed && msg.sender == bootstrap, "ARES_ONLY_BOOT");
    }

    function _onlyTimelockSelf() private view {
        require(msg.sender == timelock, "ARES_ONLY_TIMELOCK");
    }

    function seal() external onlyBootstrap {
        isSealed = true;
        bootstrap = address(0);
    }

    function setApprover(address approver, bool allowed) external onlyTimelockSelf {
        _setApprover(approver, allowed);
        require(approverCount >= threshold, "not treshhold");
    }

    function setThreshold(uint256 threshold_) external onlyTimelockSelf {
        require(threshold_ > 0, "treshhold error");
        threshold = threshold_;
        require(approverCount >= threshold, "not aproval treshhold");
    }

    function domainSeparator() public view returns (bytes32) {
        return AresEIP712.domainSeparator(NAME, VERSION, address(this));
    }

    function approvalDigest(bytes32 proposalId, uint256 deadline, uint256 nonce) public view returns (bytes32) {
        bytes32 structHash = AresHash.keccak(abi.encode(APPROVE_TYPEHASH, proposalId, deadline, nonce, timelock, treasury));
        return AresEIP712.hashTypedData(domainSeparator(), structHash);
    }

    function consumeApprovals(bytes32 proposalId, bytes[] calldata signatures, uint256 deadline) external {
        require(msg.sender == timelock, "only timelock");
        require(block.timestamp <= deadline, "deadline");
        require(signatures.length >= threshold, "not enough dignatures");

        address[] memory seen = new address[](signatures.length);
        uint256 valid = 0;
        uint256 nonce = proposalNonces[proposalId];
        bytes32 digest = approvalDigest(proposalId, deadline, nonce);

        for (uint256 i = 0; i < signatures.length; i++) {
            address signer = digest.recover(signatures[i]);
            require(isApprover[signer], "not approver");

            for (uint256 j = 0; j < valid; j++) {
                require(seen[j] != signer, "not signer");
            }

            seen[valid] = signer;
            valid += 1;

            if (valid == threshold) {
                proposalNonces[proposalId] = nonce + 1;
                return;
            }
        }

        revert("invalid treshhold proposal");
    }

    function canConsumeApprovals(bytes32 proposalId, bytes[] calldata signatures, uint256 deadline)
        external
        view
        returns (bool)
    {
        if (block.timestamp > deadline) return false;
        if (signatures.length < threshold) return false;

        address[] memory seen = new address[](signatures.length);
        uint256 valid = 0;
        uint256 nonce = proposalNonces[proposalId];
        bytes32 digest = approvalDigest(proposalId, deadline, nonce);

        for (uint256 i = 0; i < signatures.length; i++) {
            address signer = digest.recover(signatures[i]);
            if (!isApprover[signer]) return false;
            for (uint256 j = 0; j < valid; j++) {
                if (seen[j] == signer) return false;
            }
            seen[valid] = signer;
            valid += 1;
            if (valid == threshold) return true;
        }

        return false;
    }

    function _setApprover(address approver, bool allowed) internal {
        require(approver != address(0), "zero approval");
        bool prior = isApprover[approver];
        if (prior == allowed) return;
        isApprover[approver] = allowed;
        if (allowed) {
            approverCount += 1;
        } else {
            approverCount -= 1;
        }
    }
}
