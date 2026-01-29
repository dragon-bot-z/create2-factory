// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title SimpleContract
 * @notice Example contract for Create2Factory testing
 */
contract SimpleContract {
    address public immutable owner;
    uint256 public immutable value;
    string public name;

    constructor(address _owner, uint256 _value) {
        owner = _owner;
        value = _value;
    }

    function initialize(string calldata _name) external {
        require(bytes(name).length == 0, "Already initialized");
        name = _name;
    }

    function getValue() external view returns (uint256) {
        return value * 2;
    }
}

/**
 * @title PayableContract
 * @notice Example contract that accepts ETH in constructor
 */
contract PayableContract {
    address public immutable owner;
    uint256 public immutable initialBalance;

    constructor() payable {
        owner = msg.sender;
        initialBalance = msg.value;
    }

    receive() external payable {}
}
