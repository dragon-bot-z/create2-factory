// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {Create2Factory} from "../src/Create2Factory.sol";
import {SimpleContract, PayableContract} from "../src/examples/SimpleContract.sol";

contract Create2FactoryTest is Test {
    Create2Factory public factory;

    address public deployer = makeAddr("deployer");
    address public user = makeAddr("user");

    event ContractDeployed(
        address indexed deployed,
        bytes32 indexed salt,
        bytes32 indexed bytecodeHash
    );

    function setUp() public {
        factory = new Create2Factory();
    }

    /*//////////////////////////////////////////////////////////////
                          BASIC DEPLOYMENT
    //////////////////////////////////////////////////////////////*/

    function test_deploy_SimpleContract() public {
        bytes32 salt = bytes32(uint256(1));
        bytes memory bytecode = abi.encodePacked(
            type(SimpleContract).creationCode,
            abi.encode(deployer, 100)
        );

        // Predict address first
        address predicted = factory.computeAddress(salt, bytecode);

        // Deploy
        address deployed = factory.deploy(salt, bytecode);

        // Verify deployment
        assertEq(deployed, predicted, "Address mismatch");
        assertTrue(factory.isDeployed(deployed), "Not deployed");

        // Verify constructor args
        SimpleContract sc = SimpleContract(deployed);
        assertEq(sc.owner(), deployer);
        assertEq(sc.value(), 100);
    }

    function test_deploy_emitsEvent() public {
        bytes32 salt = bytes32(uint256(42));
        bytes memory bytecode = abi.encodePacked(
            type(SimpleContract).creationCode,
            abi.encode(user, 500)
        );

        address predicted = factory.computeAddress(salt, bytecode);
        bytes32 bytecodeHash = keccak256(bytecode);

        vm.expectEmit(true, true, true, false);
        emit ContractDeployed(predicted, salt, bytecodeHash);

        factory.deploy(salt, bytecode);
    }

    function test_deploy_PayableContract() public {
        bytes32 salt = bytes32(uint256(2));
        bytes memory bytecode = type(PayableContract).creationCode;

        // Deploy with 1 ETH
        vm.deal(address(this), 1 ether);
        address deployed = factory.deploy{value: 1 ether}(salt, bytecode);

        PayableContract pc = PayableContract(payable(deployed));
        assertEq(pc.initialBalance(), 1 ether);
        assertEq(address(deployed).balance, 1 ether);
    }

    /*//////////////////////////////////////////////////////////////
                        ADDRESS COMPUTATION
    //////////////////////////////////////////////////////////////*/

    function test_computeAddress_deterministic() public view {
        bytes32 salt = bytes32(uint256(123));
        bytes memory bytecode = abi.encodePacked(
            type(SimpleContract).creationCode,
            abi.encode(address(0), 0)
        );

        // Same inputs = same output
        address addr1 = factory.computeAddress(salt, bytecode);
        address addr2 = factory.computeAddress(salt, bytecode);
        assertEq(addr1, addr2);
    }

    function test_computeAddress_differentSalt() public view {
        bytes memory bytecode = abi.encodePacked(
            type(SimpleContract).creationCode,
            abi.encode(address(0), 0)
        );

        address addr1 = factory.computeAddress(bytes32(uint256(1)), bytecode);
        address addr2 = factory.computeAddress(bytes32(uint256(2)), bytecode);

        // Different salt = different address
        assertTrue(addr1 != addr2);
    }

    function test_computeAddressFromHash_matchesCompute() public view {
        bytes32 salt = bytes32(uint256(999));
        bytes memory bytecode = abi.encodePacked(
            type(SimpleContract).creationCode,
            abi.encode(address(0), 42)
        );

        address addr1 = factory.computeAddress(salt, bytecode);
        address addr2 = factory.computeAddressFromHash(salt, keccak256(bytecode));

        assertEq(addr1, addr2);
    }

    /*//////////////////////////////////////////////////////////////
                       DEPLOY AND INITIALIZE
    //////////////////////////////////////////////////////////////*/

    function test_deployAndInit() public {
        bytes32 salt = bytes32(uint256(3));
        bytes memory bytecode = abi.encodePacked(
            type(SimpleContract).creationCode,
            abi.encode(deployer, 200)
        );
        bytes memory initData = abi.encodeCall(SimpleContract.initialize, ("Dragon"));

        address deployed = factory.deployAndInit(salt, bytecode, initData);

        SimpleContract sc = SimpleContract(deployed);
        assertEq(sc.name(), "Dragon");
        assertEq(sc.owner(), deployer);
        assertEq(sc.value(), 200);
    }

    function test_deployAndInit_emptyInitData() public {
        bytes32 salt = bytes32(uint256(4));
        bytes memory bytecode = abi.encodePacked(
            type(SimpleContract).creationCode,
            abi.encode(deployer, 300)
        );

        // Empty init data should just deploy
        address deployed = factory.deployAndInit(salt, bytecode, "");

        assertTrue(factory.isDeployed(deployed));
    }

    /*//////////////////////////////////////////////////////////////
                              UTILITIES
    //////////////////////////////////////////////////////////////*/

    function test_computeSalt() public view {
        bytes32 salt1 = factory.computeSalt(deployer, 0);
        bytes32 salt2 = factory.computeSalt(deployer, 1);
        bytes32 salt3 = factory.computeSalt(user, 0);

        // Same deployer, different nonce = different salt
        assertTrue(salt1 != salt2);

        // Different deployer, same nonce = different salt
        assertTrue(salt1 != salt3);

        // Deterministic
        assertEq(salt1, factory.computeSalt(deployer, 0));
    }

    function test_isDeployed() public {
        bytes32 salt = bytes32(uint256(5));
        bytes memory bytecode = abi.encodePacked(
            type(SimpleContract).creationCode,
            abi.encode(address(0), 0)
        );

        address predicted = factory.computeAddress(salt, bytecode);

        assertFalse(factory.isDeployed(predicted));

        factory.deploy(salt, bytecode);

        assertTrue(factory.isDeployed(predicted));
    }

    /*//////////////////////////////////////////////////////////////
                           ERROR CASES
    //////////////////////////////////////////////////////////////*/

    function test_deploy_revertsOnZeroBytecode() public {
        bytes32 salt = bytes32(uint256(6));

        vm.expectRevert(Create2Factory.ZeroBytecode.selector);
        factory.deploy(salt, "");
    }

    function test_deploy_revertsOnAlreadyDeployed() public {
        bytes32 salt = bytes32(uint256(7));
        bytes memory bytecode = abi.encodePacked(
            type(SimpleContract).creationCode,
            abi.encode(address(0), 0)
        );

        // First deploy succeeds
        address deployed = factory.deploy(salt, bytecode);

        // Second deploy with same salt+bytecode reverts
        vm.expectRevert(
            abi.encodeWithSelector(
                Create2Factory.ContractAlreadyDeployed.selector,
                deployed
            )
        );
        factory.deploy(salt, bytecode);
    }

    function test_deploy_revertsOnInvalidBytecode() public {
        bytes32 salt = bytes32(uint256(8));
        // Invalid bytecode that will fail deployment
        bytes memory invalidBytecode = hex"deadbeef";

        vm.expectRevert(Create2Factory.DeploymentFailed.selector);
        factory.deploy(salt, invalidBytecode);
    }

    /*//////////////////////////////////////////////////////////////
                           FUZZ TESTS
    //////////////////////////////////////////////////////////////*/

    function testFuzz_deploy_deterministic(
        bytes32 salt,
        address owner,
        uint256 value
    ) public {
        bytes memory bytecode = abi.encodePacked(
            type(SimpleContract).creationCode,
            abi.encode(owner, value)
        );

        address predicted = factory.computeAddress(salt, bytecode);
        address deployed = factory.deploy(salt, bytecode);

        assertEq(deployed, predicted);

        SimpleContract sc = SimpleContract(deployed);
        assertEq(sc.owner(), owner);
        assertEq(sc.value(), value);
    }

    function testFuzz_computeSalt_deterministic(
        address deployer_,
        uint256 nonce
    ) public view {
        bytes32 salt1 = factory.computeSalt(deployer_, nonce);
        bytes32 salt2 = factory.computeSalt(deployer_, nonce);
        assertEq(salt1, salt2);
    }
}
