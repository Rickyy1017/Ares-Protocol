// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.33;

import {AresReentrancyGuard} from "../libraries/AresReentrancyGuard.sol";
import {Action} from "../interfaces/IAresTypes.sol";
import {AresHash} from "../libraries/AresHash.sol";
import {AresTreasury} from "./AresTreasury.sol";
import {AresProposalBook} from "../modules/AresProposalBook.sol";
import {AresApprovalCouncil} from "../modules/AresApprovalCouncil.sol";
import {AresGuardRail} from "../modules/AresGuardRail.sol";

contract AresTimelock is AresReentrancyGuard {
    uint64 public minDelay;
    uint64 public gracePeriod;

    mapping(bytes32 => uint256) public etaByOperation;
    mapping(bytes32 => bool) public executedOperation;

    AresTreasury public treasury;

    AresProposalBook public proposalBook;
    AresApprovalCouncil public council;
    AresGuardRail public guard;

    address public vetoGuardian;
    address public bootstrap;
    bool public isSealed;

    constructor(address bootstrap_, uint64 minDelay_, uint64 gracePeriod_, address vetoGuardian_) {
        require(bootstrap_ != address(0), "address zero bootstrap");
        require(minDelay_ > 0, "error delay");
        require(gracePeriod_ > 0, "error grace period");
        bootstrap = bootstrap_;
        minDelay = minDelay_;
        gracePeriod = gracePeriod_;
        vetoGuardian = vetoGuardian_;
    }

    modifier onlyBootstrap() {
        _onlyBootstrap();
        _;
    }

    modifier onlySelf() {
        _onlySelf();
        _;
    }

    modifier onlyVetoGuardian() {
        _onlyVetoGuardian();
        _;
    }

    function _onlyBootstrap() private view {
        require(!isSealed && msg.sender == bootstrap, "private bootsrtap");
    }

    function _onlySelf() private view {
        require(msg.sender == address(this), "only self");
    }

    // function _onlyVetoGuardian(address uint) private view {
    //     require(msg.sender == vetoGuardian, "onnly veto guardian");
    // }

    function _onlyVetoGuardian() private view {
        require(msg.sender == vetoGuardian, "only veto guardin");
    }

    function setModules(address treasury_, address proposalBook_, address council_, address guard_) external onlyBootstrap {
        require(treasury_ != address(0), "address zero treasury");
        require(proposalBook_ != address(0), "address zero proposal book");
        require(council_ != address(0), "address zero council");
        require(guard_ != address(0), "address zero guard");
        treasury = AresTreasury(payable(treasury_));
        proposalBook = AresProposalBook(proposalBook_);
        council = AresApprovalCouncil(council_);
        guard = AresGuardRail(guard_);
    }

    function seal() external onlyBootstrap {
        isSealed = true;
        bootstrap = address(0);
    }

    function setVetoGuardian(address vetoGuardian_) external onlySelf {
        vetoGuardian = vetoGuardian_;
    }

    function setMinDelay(uint64 minDelay_) external onlySelf {
        require(minDelay_ > 0, "error delay");
        minDelay = minDelay_;
    }

    function setGracePeriod(uint64 gracePeriod_) external onlySelf {
        require(gracePeriod_ > 0, "error grace period");
        gracePeriod = gracePeriod_;
    }

    function queue(bytes32 proposalId, bytes[] calldata approvals, uint256 deadline) external nonReentrant {
        AresProposalBook.ProposalStateData memory data = proposalBook.getProposal(proposalId);
        require(data.state == AresProposalBook.ProposalState.REVEALED, "state error");

        council.consumeApprovals(proposalId, approvals, deadline);
        proposalBook.markQueued(proposalId);

        uint256 eta = block.timestamp + uint256(minDelay);
        for (uint256 i = 0; i < data.actionCount; i++) {
            bytes32 opId = operationId(proposalId, i);
            require(etaByOperation[opId] == 0, "already queued");
            etaByOperation[opId] = eta;
        }

        proposalBook.refundBondToProposer(proposalId);
    }

    function execute(bytes32 proposalId, uint256 actionIndex) external nonReentrant returns (bytes memory) {
        bytes32 opId = operationId(proposalId, actionIndex);
        uint256 eta = etaByOperation[opId];
        require(eta != 0, "not queued");
        require(!executedOperation[opId], "already done");
        require(block.timestamp >= eta, "too early");
        require(block.timestamp <= eta + uint256(gracePeriod), "grace perioud expired");

        executedOperation[opId] = true;
        etaByOperation[opId] = 0;

        Action memory action = proposalBook.getAction(proposalId, actionIndex);
        guard.preExecute(action);

        bytes memory ret = treasury.execute(action.target, action.value, action.data);
        proposalBook.noteActionExecuted(proposalId);
        return ret;
    }

    function cancel(bytes32 proposalId) external onlyVetoGuardian nonReentrant {
        AresProposalBook.ProposalStateData memory data = proposalBook.getProposal(proposalId);
        require(
            data.state == AresProposalBook.ProposalState.REVEALED || data.state == AresProposalBook.ProposalState.QUEUED,
            "error state"
        );

        for (uint256 i = 0; i < data.actionCount; i++) {
            bytes32 opId = operationId(proposalId, i);
            etaByOperation[opId] = 0;
        }

        proposalBook.cancelFromTimelock(proposalId);
        if (data.bond != 0) {
            proposalBook.collectBond(proposalId, address(treasury));
        }
    }

    function operationId(bytes32 proposalId, uint256 actionIndex) public pure returns (bytes32) {
        return AresHash.keccak(abi.encodePacked(bytes1(0xB1), proposalId, actionIndex));
    }
}
