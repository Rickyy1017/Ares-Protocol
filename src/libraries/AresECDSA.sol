pragma solidity ^0.8.13;

library AresECDSA {
    uint256 internal constant SECP256K1N_HALF =
        0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;

    function recover(bytes32 digest, bytes memory signature) internal pure returns (address) {
        require(signature.length == 65, "signature length error");

        bytes32 r;
        bytes32 s;
        uint8 v;

        assembly {
            r := mload(add(signature, 0x20))
            s := mload(add(signature, 0x40))
            v := byte(0, mload(add(signature, 0x60)))
        }

        if (v < 27) v += 27;
        require(v == 27 || v == 28, "error v");
        require(uint256(s) <= SECP256K1N_HALF, "error s");

        address signer = ecrecover(digest, v, r, s);
        require(signer != address(0), "signer errorr");
        return signer;
    }
}
