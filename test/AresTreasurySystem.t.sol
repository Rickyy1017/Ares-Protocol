pragma solidity ^0.8.33;

import {Test} from "../lib/forge-std/src/Test.sol";

import {Action, ActionKind} from "../src/interfaces/IAresTypes.sol";
import {IERC20} from "../src/interfaces/IERC20.sol";

import {AresTimelock} from "../src/core/AresTimelock.sol";
import {AresTreasury} from "../src/core/AresTreasury.sol";
import {AresProposalBook} from "../src/modules/AresProposalBook.sol";
import {AresApprovalCouncil} from "../src/modules/AresApprovalCouncil.sol";
import {AresGuardRail} from "../src/modules/AresGuardRail.sol";
import {AresRewardsMerkle} from "../src/modules/AresRewardsMerkle.sol";
import {AresToken} from "../src/core/AresToken.sol";

import {Reenterer} from "./helpers/Reenterer.sol";

contract AresTreasurySystemTest is Test {
    uint256 internal ericKey = 1;
    uint256 internal josephKey = 2;
    uint256 internal emmanuelKey = 3;
    uint256 internal ednaKey = 4;

    address internal eric;
    address internal joseph;
    address internal emmanuel;
    address internal edna;

    AresTimelock internal timelock;
    AresTreasury internal treasury;
    AresProposalBook internal proposalBook;
    AresApprovalCouncil internal council;
    AresGuardRail internal guard;
    AresRewardsMerkle internal rewards;

    AresToken internal token;

    function setUp() public {
        eric = vm.addr(ericKey);
        joseph = vm.addr(josephKey);
        emmanuel = vm.addr(emmanuelKey);
        edna = vm.addr(ednaKey);

        vm.deal(eric, 10 ether);
        vm.deal(edna, 10 ether);

        timelock = new AresTimelock(edna, 2 days, 7 days, edna);
        treasury = new AresTreasury(address(timelock));
        proposalBook = new AresProposalBook(edna, 0.1 ether, 1 days, 30 days);
        guard = new AresGuardRail(edna, address(timelock));
        rewards = new AresRewardsMerkle(edna, address(timelock));

        address[] memory approvers = new address[](3);
        approvers[0] = joseph;
        approvers[1] = emmanuel;
        approvers[2] = edna;
        council = new AresApprovalCouncil(edna, address(timelock), address(treasury), approvers, 2);

        vm.startPrank(edna);
        proposalBook.setTimelock(address(timelock));
        proposalBook.setGuardian(edna);
        proposalBook.seal();
        guard.seal();
        rewards.seal();
        council.seal();
        timelock.setModules(address(treasury), address(proposalBook), address(council), address(guard));
        timelock.seal();
        vm.stopPrank();

        token = new AresToken(address(timelock), "ARES Token", "ARES", 18);

        vm.prank(address(timelock));
        token.mint(address(treasury), 1_000_000 ether);
        vm.deal(address(treasury), 100 ether);

        vm.startPrank(address(timelock));
        guard.setDailyLimit(address(0), 1_000 ether);
        guard.setDailyLimit(address(token), 1_000_000 ether);
        guard.setTargetAllowed(address(token), true);
        guard.setSelectorAllowed(address(token), IERC20.transfer.selector, true);
        vm.stopPrank();
    }

    function test_ProposalLifecycle_ERC20Transfer() public {
        Action[] memory actions = new Action[](1);
        actions[0] = Action({
            kind: ActionKind.ERC20_TRANSFER,
            target: address(token),
            value: 0,
            data: abi.encodeWithSelector(IERC20.transfer.selector, emmanuel, 123 ether)
        });

        bytes32 descriptionHash = keccak256(bytes("eric pays emmanuel"));
        bytes32 salt = keccak256(bytes("edna salt"));
        bytes32 actionsHash = keccak256(abi.encode(actions));
        bytes32 commitment = keccak256(abi.encode(eric, actionsHash, descriptionHash, salt));

        vm.prank(eric);
        proposalBook.commit{value: 0.1 ether}(commitment);

        vm.warp(block.timestamp + 1 days);

        vm.prank(eric);
        bytes32 proposalId = proposalBook.reveal(actions, descriptionHash, salt);

        uint256 deadline = block.timestamp + 1 days;
        uint256 nonce = council.proposalNonces(proposalId);
        bytes32 digest = council.approvalDigest(proposalId, deadline, nonce);

        bytes[] memory approvals = new bytes[](2);
        approvals[0] = _sign(josephKey, digest);
        approvals[1] = _sign(emmanuelKey, digest);

        uint256 ericBefore = eric.balance;
        timelock.queue(proposalId, approvals, deadline);
        assertEq(eric.balance, ericBefore + 0.1 ether);

        vm.warp(block.timestamp + 2 days);
        timelock.execute(proposalId, 0);
        assertEq(token.balanceOf(emmanuel), 123 ether);
    }

    function test_RevealEarlyReverts() public {
        Action[] memory actions = new Action[](1);
        actions[0] = Action({
            kind: ActionKind.ETH_TRANSFER,
            target: joseph,
            value: 1 ether,
            data: ""
        });

        bytes32 descriptionHash = keccak256(bytes("eric pays joseph"));
        bytes32 salt = bytes32(uint256(123));
        bytes32 actionsHash = keccak256(abi.encode(actions));
        bytes32 commitment = keccak256(abi.encode(eric, actionsHash, descriptionHash, salt));

        vm.prank(eric);
        proposalBook.commit{value: 0.1 ether}(commitment);

        vm.prank(eric);
        vm.expectRevert(bytes("reveal too early"));
        proposalBook.reveal(actions, descriptionHash, salt);
    }

    function test_RevealWrongSaltReverts() public {
        Action[] memory actions = new Action[](1);
        actions[0] = Action({
            kind: ActionKind.ETH_TRANSFER,
            target: joseph,
            value: 1 ether,
            data: ""
        });

        bytes32 descriptionHash = keccak256(bytes("salt mismatch"));
        bytes32 saltGood = bytes32(uint256(1));
        bytes32 saltBad = bytes32(uint256(2));
        bytes32 actionsHash = keccak256(abi.encode(actions));
        bytes32 commitment = keccak256(abi.encode(eric, actionsHash, descriptionHash, saltGood));

        vm.prank(eric);
        proposalBook.commit{value: 0.1 ether}(commitment);
        vm.warp(block.timestamp + 1 days);

        vm.prank(eric);
        vm.expectRevert(bytes("zero commit"));
        proposalBook.reveal(actions, descriptionHash, saltBad);
    }

    function test_QueueInvalidSignatureReverts() public {
        Action[] memory actions = new Action[](1);
        actions[0] = Action({
            kind: ActionKind.ERC20_TRANSFER,
            target: address(token),
            value: 0,
            data: abi.encodeWithSelector(IERC20.transfer.selector, joseph, 10 ether)
        });

        bytes32 descriptionHash = keccak256(bytes("bad sig"));
        bytes32 salt = bytes32(uint256(9));
        bytes32 actionsHash = keccak256(abi.encode(actions));
        bytes32 commitment = keccak256(abi.encode(eric, actionsHash, descriptionHash, salt));

        vm.prank(eric);
        proposalBook.commit{value: 0.1 ether}(commitment);
        vm.warp(block.timestamp + 1 days);

        vm.prank(eric);
        bytes32 proposalId = proposalBook.reveal(actions, descriptionHash, salt);

        uint256 deadline = block.timestamp + 1 days;
        bytes32 digest = council.approvalDigest(proposalId, deadline, council.proposalNonces(proposalId));

        bytes[] memory approvals = new bytes[](2);
        approvals[0] = _sign(ericKey, digest);
        approvals[1] = _sign(ericKey, digest);

        vm.expectRevert(bytes("not approver"));
        timelock.queue(proposalId, approvals, deadline);
    }

    function test_SignatureReplayBlockedByNonce() public {
        Action[] memory actions = new Action[](1);
        actions[0] = Action({
            kind: ActionKind.ETH_TRANSFER,
            target: joseph,
            value: 1 ether,
            data: ""
        });

        bytes32 descriptionHash = keccak256(bytes("nonce test"));
        bytes32 salt = keccak256(bytes("eric salt"));
        bytes32 actionsHash = keccak256(abi.encode(actions));
        bytes32 commitment = keccak256(abi.encode(eric, actionsHash, descriptionHash, salt));

        vm.prank(eric);
        proposalBook.commit{value: 0.1 ether}(commitment);
        vm.warp(block.timestamp + 1 days);

        vm.prank(eric);
        bytes32 proposalId = proposalBook.reveal(actions, descriptionHash, salt);

        uint256 deadline = block.timestamp + 1 days;
        uint256 nonce = council.proposalNonces(proposalId);
        bytes32 digest = council.approvalDigest(proposalId, deadline, nonce);

        bytes[] memory approvals = new bytes[](2);
        approvals[0] = _sign(josephKey, digest);
        approvals[1] = _sign(ednaKey, digest);

        assertTrue(council.canConsumeApprovals(proposalId, approvals, deadline));
        timelock.queue(proposalId, approvals, deadline);
        assertFalse(council.canConsumeApprovals(proposalId, approvals, deadline));
    }

    function test_ExecuteTooEarlyReverts() public {
        bytes32 proposalId = _queueSimpleEthTransferProposal();
        vm.expectRevert(bytes("too early"));
        timelock.execute(proposalId, 0);
    }

    function test_ExecuteNotQueuedReverts() public {
        vm.expectRevert(bytes("not queued"));
        timelock.execute(bytes32(uint256(123)), 0);
    }

    function test_ExecuteTwiceReverts() public {
        bytes32 proposalId = _queueSimpleEthTransferProposal();
        vm.warp(block.timestamp + 2 days);
        timelock.execute(proposalId, 0);
        vm.expectRevert(bytes("not queued"));
        timelock.execute(proposalId, 0);
    }

    function test_GuardBlocksUnallowedTarget() public {
        AresToken other = new AresToken(address(timelock), "Other Token", "OTH", 18);
        vm.prank(address(timelock));
        other.mint(address(treasury), 1000 ether);

        Action[] memory actions = new Action[](1);
        actions[0] = Action({
            kind: ActionKind.ERC20_TRANSFER,
            target: address(other),
            value: 0,
            data: abi.encodeWithSelector(IERC20.transfer.selector, joseph, 10 ether)
        });

        bytes32 descriptionHash = keccak256(bytes("other token"));
        bytes32 salt = bytes32(uint256(11));
        bytes32 actionsHash = keccak256(abi.encode(actions));
        bytes32 commitment = keccak256(abi.encode(eric, actionsHash, descriptionHash, salt));

        vm.prank(eric);
        proposalBook.commit{value: 0.1 ether}(commitment);
        vm.warp(block.timestamp + 1 days);

        vm.prank(eric);
        bytes32 proposalId = proposalBook.reveal(actions, descriptionHash, salt);

        uint256 deadline = block.timestamp + 1 days;
        bytes32 digest = council.approvalDigest(proposalId, deadline, council.proposalNonces(proposalId));
        bytes[] memory approvals = new bytes[](2);
        approvals[0] = _sign(josephKey, digest);
        approvals[1] = _sign(emmanuelKey, digest);

        timelock.queue(proposalId, approvals, deadline);
        vm.warp(block.timestamp + 2 days);

        vm.expectRevert(bytes("token not allowed "));
        timelock.execute(proposalId, 0);
    }

    function test_ReentrancyAttemptFails() public {
        Reenterer reenterer = new Reenterer(timelock);

        vm.startPrank(address(timelock));
        guard.setTargetAllowed(address(reenterer), true);
        guard.setSelectorAllowed(address(reenterer), Reenterer.attack.selector, true);
        vm.stopPrank();

        Action[] memory actions = new Action[](1);
        actions[0] = Action({
            kind: ActionKind.CALL,
            target: address(reenterer),
            value: 0,
            data: abi.encodeWithSelector(Reenterer.attack.selector)
        });

        bytes32 descriptionHash = keccak256(bytes("reenter"));
        bytes32 salt = bytes32(uint256(12));
        bytes32 actionsHash = keccak256(abi.encode(actions));
        bytes32 commitment = keccak256(abi.encode(eric, actionsHash, descriptionHash, salt));

        vm.prank(eric);
        proposalBook.commit{value: 0.1 ether}(commitment);
        vm.warp(block.timestamp + 1 days);
        vm.prank(eric);
        bytes32 proposalId = proposalBook.reveal(actions, descriptionHash, salt);

        reenterer.arm(proposalId, 0);

        uint256 deadline = block.timestamp + 1 days;
        bytes32 digest = council.approvalDigest(proposalId, deadline, council.proposalNonces(proposalId));
        bytes[] memory approvals = new bytes[](2);
        approvals[0] = _sign(josephKey, digest);
        approvals[1] = _sign(emmanuelKey, digest);

        timelock.queue(proposalId, approvals, deadline);
        vm.warp(block.timestamp + 2 days);

        vm.expectRevert(bytes("call failed"));
        timelock.execute(proposalId, 0);
    }

    function test_MerkleRewards_ClaimAndDoubleClaimReverts() public {
        vm.prank(address(timelock));
        token.mint(address(rewards), 10_000 ether);

        uint256 epoch = 1;
        uint256 index0 = 0;
        uint256 index1 = 1;
        uint256 index2 = 2;
        uint256 index3 = 3;

        bytes32 leaf0 = keccak256(abi.encodePacked(epoch, index0, eric, uint256(10 ether)));
        bytes32 leaf1 = keccak256(abi.encodePacked(epoch, index1, joseph, uint256(11 ether)));
        bytes32 leaf2 = keccak256(abi.encodePacked(epoch, index2, emmanuel, uint256(12 ether)));
        bytes32 leaf3 = keccak256(abi.encodePacked(epoch, index3, edna, uint256(13 ether)));

        bytes32 h01 = _hashPair(leaf0, leaf1);
        bytes32 h23 = _hashPair(leaf2, leaf3);
        bytes32 root = _hashPair(h01, h23);

        vm.prank(address(timelock));
        rewards.setEpochRoot(epoch, address(token), root);

        bytes32[] memory proof0 = new bytes32[](2);
        proof0[0] = leaf1;
        proof0[1] = h23;

        rewards.claim(epoch, index0, eric, 10 ether, proof0);
        assertEq(token.balanceOf(eric), 10 ether);

        vm.expectRevert(bytes("already claimed"));
        rewards.claim(epoch, index0, eric, 10 ether, proof0);
    }

    function _queueSimpleEthTransferProposal() internal returns (bytes32 proposalId) {
        Action[] memory actions = new Action[](1);
        actions[0] = Action({
            kind: ActionKind.ETH_TRANSFER,
            target: joseph,
            value: 1 ether,
            data: ""
        });

        bytes32 descriptionHash = keccak256(bytes("eth transfer"));
        bytes32 salt = bytes32(uint256(7));
        bytes32 actionsHash = keccak256(abi.encode(actions));
        bytes32 commitment = keccak256(abi.encode(eric, actionsHash, descriptionHash, salt));

        vm.prank(eric);
        proposalBook.commit{value: 0.1 ether}(commitment);
        vm.warp(block.timestamp + 1 days);

        vm.prank(eric);
        proposalId = proposalBook.reveal(actions, descriptionHash, salt);

        uint256 deadline = block.timestamp + 1 days;
        bytes32 digest = council.approvalDigest(proposalId, deadline, council.proposalNonces(proposalId));

        bytes[] memory approvals = new bytes[](2);
        approvals[0] = _sign(josephKey, digest);
        approvals[1] = _sign(emmanuelKey, digest);

        timelock.queue(proposalId, approvals, deadline);
    }

    function _hashPair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a <= b ? keccak256(abi.encodePacked(a, b)) : keccak256(abi.encodePacked(b, a));
    }

    function _sign(uint256 key, bytes32 digest) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);
        return abi.encodePacked(r, s, v);
    }
}
