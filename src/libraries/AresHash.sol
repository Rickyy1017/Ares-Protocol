pragma solidity ^0.8.13;

library AresHash {
    function keccak(bytes memory data) internal pure returns (bytes32 result) {
        assembly {
            result := keccak256(add(data, 0x20), mload(data))
        }
    }
}
