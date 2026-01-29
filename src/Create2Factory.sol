// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title Create2Factory
 * @notice Deploy contracts to deterministic addresses using CREATE2
 * @dev The same salt + bytecode = same address on any EVM chain
 *
 * How CREATE2 works:
 *   address = keccak256(0xff ++ factory ++ salt ++ keccak256(bytecode))[12:]
 *
 * This enables:
 * - Predicting contract addresses before deployment
 * - Same address on multiple chains (with same factory)
 * - Counterfactual instantiation (interact before deploying)
 */
contract Create2Factory {
    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    /// @notice Emitted when a contract is deployed
    /// @param deployed The address of the deployed contract
    /// @param salt The salt used for deployment
    /// @param bytecodeHash Hash of the deployed bytecode
    event ContractDeployed(
        address indexed deployed,
        bytes32 indexed salt,
        bytes32 indexed bytecodeHash
    );

    /*//////////////////////////////////////////////////////////////
                               ERRORS
    //////////////////////////////////////////////////////////////*/

    error DeploymentFailed();
    error ZeroBytecode();
    error ContractAlreadyDeployed(address existingContract);

    /*//////////////////////////////////////////////////////////////
                            DEPLOY FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Deploy a contract using CREATE2
     * @param salt Unique value to determine the deployment address
     * @param bytecode The contract creation code (constructor + args encoded)
     * @return deployed The address of the deployed contract
     *
     * @dev The bytecode must include:
     *      - The contract creation code
     *      - Constructor arguments (if any) appended via abi.encodePacked
     *
     * Example:
     *   bytes memory bytecode = abi.encodePacked(
     *       type(MyContract).creationCode,
     *       abi.encode(constructorArg1, constructorArg2)
     *   );
     */
    function deploy(bytes32 salt, bytes memory bytecode)
        external
        payable
        returns (address deployed)
    {
        if (bytecode.length == 0) revert ZeroBytecode();

        // Check if already deployed
        address predicted = computeAddress(salt, bytecode);
        if (predicted.code.length > 0) {
            revert ContractAlreadyDeployed(predicted);
        }

        // Deploy using CREATE2
        assembly {
            deployed := create2(
                callvalue(),      // Forward any ETH sent
                add(bytecode, 32), // Bytecode starts after length prefix
                mload(bytecode),   // Bytecode length
                salt
            )
        }

        if (deployed == address(0)) revert DeploymentFailed();

        emit ContractDeployed(deployed, salt, keccak256(bytecode));
    }

    /**
     * @notice Deploy and call an initialization function
     * @param salt Unique value for CREATE2
     * @param bytecode Contract creation code with constructor args
     * @param initData Calldata for post-deployment initialization
     * @return deployed The deployed contract address
     *
     * @dev Useful for:
     *      - Initializing proxies
     *      - Two-step initialization patterns
     *      - Post-deployment setup that can't be in constructor
     */
    function deployAndInit(
        bytes32 salt,
        bytes memory bytecode,
        bytes calldata initData
    ) external payable returns (address deployed) {
        if (bytecode.length == 0) revert ZeroBytecode();

        address predicted = computeAddress(salt, bytecode);
        if (predicted.code.length > 0) {
            revert ContractAlreadyDeployed(predicted);
        }

        assembly {
            deployed := create2(0, add(bytecode, 32), mload(bytecode), salt)
        }

        if (deployed == address(0)) revert DeploymentFailed();

        // Call initialization function with any ETH
        if (initData.length > 0) {
            (bool success,) = deployed.call{value: msg.value}(initData);
            require(success, "Init failed");
        }

        emit ContractDeployed(deployed, salt, keccak256(bytecode));
    }

    /*//////////////////////////////////////////////////////////////
                           ADDRESS COMPUTATION
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Compute the CREATE2 address without deploying
     * @param salt The salt that will be used
     * @param bytecode The bytecode that will be deployed
     * @return The address where the contract would be deployed
     *
     * @dev Formula: keccak256(0xff ++ address(this) ++ salt ++ keccak256(bytecode))[12:]
     */
    function computeAddress(bytes32 salt, bytes memory bytecode)
        public
        view
        returns (address)
    {
        return address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0xff),
                            address(this),
                            salt,
                            keccak256(bytecode)
                        )
                    )
                )
            )
        );
    }

    /**
     * @notice Compute address using bytecode hash (more gas efficient)
     * @param salt The salt that will be used
     * @param bytecodeHash keccak256 hash of the bytecode
     * @return The address where the contract would be deployed
     */
    function computeAddressFromHash(bytes32 salt, bytes32 bytecodeHash)
        public
        view
        returns (address)
    {
        return address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0xff),
                            address(this),
                            salt,
                            bytecodeHash
                        )
                    )
                )
            )
        );
    }

    /*//////////////////////////////////////////////////////////////
                              UTILITIES
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Check if a contract exists at an address
     * @param addr The address to check
     * @return True if contract code exists at the address
     */
    function isDeployed(address addr) external view returns (bool) {
        return addr.code.length > 0;
    }

    /**
     * @notice Generate a salt from deployer and nonce
     * @param deployer The deployer's address
     * @param nonce A unique nonce per deployer
     * @return A deterministic salt
     *
     * @dev Useful pattern: each deployer can have their own namespace
     */
    function computeSalt(address deployer, uint256 nonce)
        external
        pure
        returns (bytes32)
    {
        return keccak256(abi.encodePacked(deployer, nonce));
    }
}
