pragma solidity ^0.8.33;

interface IUUPSUpgradeable {
    function upgradeTo(address newImplementation) external;
}
