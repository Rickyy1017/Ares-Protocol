pragma solidity ^0.8.33;

import {Action} from "../interfaces/IAresTypes.sol";
import {AresHash} from "../libraries/AresHash.sol";

contract AresProposalBook {
    enum ProposalState {
        NONE,
        COMMITTED,
        REVEALED,
        QUEUED,
        EXECUTED,
        CANCELED
    }

    struct CommitmentState {
        address proposer;
        uint64 committedAt;
        uint256 bond;
        bool revealed;
    }

    struct ProposalStateData {
        ProposalState state;
        address proposer;
        bytes32 descriptionHash;
        bytes32 actionsHash;
        uint64 revealedAt;
        uint32 actionCount;
        uint32 executedCount;
        uint256 bond;
    }

    mapping(bytes32 => CommitmentState) public commitmentState;
    mapping(bytes32 => ProposalStateData) public proposalState;
    mapping(bytes32 => mapping(uint256 => Action)) private proposalActions;

    uint256 public proposalBondWei;
    uint64 public minCommitDelay;
    uint64 public maxRevealDelay;

    address public timelock;
    address public guardian;
    address public bootstrap;
    bool public isSealed;

    constructor(address bootstrap_, uint256 proposalBondWei_, uint64 minCommitDelay_, uint64 maxRevealDelay_) {
        require(bootstrap_ != address(0), "zero boot detected");
        bootstrap = bootstrap_;
        proposalBondWei = proposalBondWei_;
        minCommitDelay = minCommitDelay_;
        maxRevealDelay = maxRevealDelay_;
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
        require(!isSealed && msg.sender == bootstrap, "only boot ");
    }

    function _onlyTimelock() private view {
        require(msg.sender == timelock, "only timelock");
    }

    function setTimelock(address timelock_) external onlyBootstrap {
        require(timelock_ != address(0), "zero timelock");
        timelock = timelock_;
    }

    function setGuardian(address guardian_) external onlyBootstrap {
        guardian = guardian_;
    }

    function setProposalBondWei(uint256 proposalBondWei_) external onlyBootstrap {
        proposalBondWei = proposalBondWei_;
    }

    function seal() external onlyBootstrap {
        isSealed = true;
        bootstrap = address(0);
    }

    function commit(bytes32 commitment) external payable returns (bytes32) {
        require(commitment != bytes32(0), "zero commit");
        require(commitmentState[commitment].committedAt == 0, "commit already exist");
        require(msg.value == proposalBondWei, "error proposal bond");

        commitmentState[commitment] = CommitmentState({
            proposer: msg.sender,
            committedAt: uint64(block.timestamp),
            bond: msg.value,
            revealed: false
        });

        return commitment;
    }

    function reveal(Action[] calldata actions, bytes32 descriptionHash, bytes32 salt) external returns (bytes32 proposalId) {
        require(actions.length > 0, "no actions");
        require(actions.length <= 20, "too many actions");

        bytes32 actionsHash = AresHash.keccak(abi.encode(actions));
        bytes32 commitment = AresHash.keccak(abi.encode(msg.sender, actionsHash, descriptionHash, salt));

        CommitmentState storage entry = commitmentState[commitment];
        require(entry.committedAt != 0, "zero commit");
        require(entry.proposer == msg.sender, "not proposer");
        require(!entry.revealed, "already revealed");
        require(block.timestamp >= uint256(entry.committedAt) + uint256(minCommitDelay), "reveal too early");
        require(block.timestamp <= uint256(entry.committedAt) + uint256(maxRevealDelay), "reveal too late");

        proposalId = AresHash.keccak(abi.encodePacked(bytes1(0xA1), commitment));
        require(proposalState[proposalId].state == ProposalState.NONE, "proposal exist");

        for (uint256 i = 0; i < actions.length; i++) {
            proposalActions[proposalId][i] = actions[i];
        }

        proposalState[proposalId] = ProposalStateData({
            state: ProposalState.REVEALED,
            proposer: msg.sender,
            descriptionHash: descriptionHash,
            actionsHash: actionsHash,
            revealedAt: uint64(block.timestamp),
            actionCount: uint32(actions.length),
            executedCount: 0,
            bond: entry.bond
        });

        entry.revealed = true;
    }

    function getAction(bytes32 proposalId, uint256 actionIndex) external view returns (Action memory) {
        require(actionIndex < proposalState[proposalId].actionCount, "bad index");
        return proposalActions[proposalId][actionIndex];
    }

    function getProposal(bytes32 proposalId) external view returns (ProposalStateData memory) {
        return proposalState[proposalId];
    }

    function markQueued(bytes32 proposalId) external onlyTimelock {
        ProposalStateData storage data = proposalState[proposalId];
        require(data.state == ProposalState.REVEALED, "bad state");
        data.state = ProposalState.QUEUED;
    }

    function noteActionExecuted(bytes32 proposalId) external onlyTimelock {
        ProposalStateData storage data = proposalState[proposalId];
        require(data.state == ProposalState.QUEUED, "bad state");
        require(data.executedCount < data.actionCount, "all done");
        data.executedCount += 1;
        if (data.executedCount == data.actionCount) {
            data.state = ProposalState.EXECUTED;
        }
    }

    function refundBondToProposer(bytes32 proposalId) external onlyTimelock {
        ProposalStateData storage data = proposalState[proposalId];
        uint256 bond = data.bond;
        require(bond != 0, "no bond");
        data.bond = 0;
        (bool ok,) = data.proposer.call{value: bond}("");
        require(ok, "refund failed");
    }

    function collectBond(bytes32 proposalId, address to) external onlyTimelock {
        ProposalStateData storage data = proposalState[proposalId];
        uint256 bond = data.bond;
        require(bond != 0, "no bond");
        data.bond = 0;
        (bool ok,) = to.call{value: bond}("");
        require(ok, "collect failed");
    }

    function cancel(bytes32 proposalId) external {
        ProposalStateData storage data = proposalState[proposalId];
        require(data.state == ProposalState.REVEALED || data.state == ProposalState.QUEUED, "bad state");
        require(msg.sender == guardian || msg.sender == data.proposer, "no cancel auth");
        data.state = ProposalState.CANCELED;
    }

    function cancelFromTimelock(bytes32 proposalId) external onlyTimelock {
        ProposalStateData storage data = proposalState[proposalId];
        require(data.state == ProposalState.REVEALED || data.state == ProposalState.QUEUED, "error state");
        data.state = ProposalState.CANCELED;
    }
}
