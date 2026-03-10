pragma solidity ^0.8.13;

import {AresHash} from "./AresHash.sol";

library AresEIP712 {
    bytes32 internal constant DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");

    function domainSeparator(string memory name, string memory version, address verifyingContract)
        internal
        view
        returns (bytes32)
    {
        bytes32 nameHash = AresHash.keccak(bytes(name));
        bytes32 versionHash = AresHash.keccak(bytes(version));
        bytes32 domainTypehash = DOMAIN_TYPEHASH;
        bytes32 result;
        assembly {
            let ptr := mload(0x40)
            mstore(ptr, domainTypehash)
            mstore(add(ptr, 0x20), nameHash)
            mstore(add(ptr, 0x40), versionHash)
            mstore(add(ptr, 0x60), chainid())
            mstore(add(ptr, 0x80), verifyingContract)
            result := keccak256(ptr, 0xA0)
        }
        return result;
    }

    function hashTypedData(bytes32 domain, bytes32 structHash) internal pure returns (bytes32) {
        bytes32 result;
        assembly {
            let ptr := mload(0x40)
            mstore(ptr, shl(240, 0x1901))
            mstore(add(ptr, 0x02), domain)
            mstore(add(ptr, 0x22), structHash)
            result := keccak256(ptr, 0x42)
        }
        return result;
    }
}
