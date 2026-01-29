# Create2 Factory

Deploy contracts to deterministic addresses using CREATE2. Same bytecode + same salt = same address on any EVM chain.

## Overview

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                        CREATE2 DETERMINISTIC DEPLOYMENT                     │
│                                                                             │
│   The CREATE2 Formula:                                                      │
│   ┌─────────────────────────────────────────────────────────────────────┐   │
│   │  address = keccak256(0xff ++ factory ++ salt ++ keccak256(code))[12:]│   │
│   └─────────────────────────────────────────────────────────────────────┘   │
│                                                                             │
│   Same factory + same salt + same bytecode = SAME ADDRESS (any chain)       │
│                                                                             │
│   ┌──────────────┐     ┌──────────────┐     ┌──────────────┐               │
│   │   Ethereum   │     │     Base     │     │   Arbitrum   │               │
│   │   Factory    │     │   Factory    │     │   Factory    │               │
│   │  0x1234...   │     │  0x1234...   │     │  0x1234...   │               │
│   │      │       │     │      │       │     │      │       │               │
│   │      ▼       │     │      ▼       │     │      ▼       │               │
│   │  0xABCD...   │     │  0xABCD...   │     │  0xABCD...   │               │
│   │  (MyToken)   │     │  (MyToken)   │     │  (MyToken)   │               │
│   └──────────────┘     └──────────────┘     └──────────────┘               │
│                                                                             │
│   ✓ Predict address before deployment                                       │
│   ✓ Deploy to same address on multiple chains                               │
│   ✓ Counterfactual: interact with address before it exists                  │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Why CREATE2?

| Use Case | Benefit |
|----------|---------|
| **Cross-chain deployment** | Same address on Ethereum, Base, Arbitrum, etc. |
| **Counterfactual wallets** | Users can receive funds before wallet is deployed |
| **Pre-computed addresses** | Generate addresses off-chain, deploy later |
| **Proxy factories** | Deploy identical proxies with predictable addresses |
| **Vanity addresses** | Mine for addresses with specific patterns |

## Functions

### Deployment

| Function | Description |
|----------|-------------|
| `deploy(salt, bytecode)` | Deploy contract with CREATE2, optionally forward ETH |
| `deployAndInit(salt, bytecode, initData)` | Deploy and call initialization function |

### Address Computation

| Function | Description |
|----------|-------------|
| `computeAddress(salt, bytecode)` | Predict deployment address |
| `computeAddressFromHash(salt, bytecodeHash)` | Predict using bytecode hash (gas efficient) |

### Utilities

| Function | Description |
|----------|-------------|
| `isDeployed(address)` | Check if contract exists at address |
| `computeSalt(deployer, nonce)` | Generate deterministic salt per deployer |

## Usage Examples

### Basic Deployment

```solidity
// Prepare bytecode with constructor args
bytes memory bytecode = abi.encodePacked(
    type(MyToken).creationCode,
    abi.encode("Dragon Token", "DRGN", 18)
);

// Pick a salt
bytes32 salt = keccak256("my-unique-salt-v1");

// Predict the address
address predicted = factory.computeAddress(salt, bytecode);

// Deploy
address deployed = factory.deploy(salt, bytecode);
assert(deployed == predicted); // Always true!
```

### Cross-Chain Same Address

```solidity
// On Ethereum, Base, Arbitrum, etc.
// As long as factory is at same address on all chains:

bytes32 salt = bytes32(uint256(1));
bytes memory bytecode = type(MyContract).creationCode;

// This will be the SAME address on every chain
address predictedOnAllChains = factory.computeAddress(salt, bytecode);
```

### Deploy with Initialization

```solidity
// For contracts that need post-deployment setup
bytes memory bytecode = type(MyProxy).creationCode;
bytes memory initData = abi.encodeCall(
    MyProxy.initialize,
    (owner, admin, baseURI)
);

address proxy = factory.deployAndInit(salt, bytecode, initData);
```

### Deploy Payable Contracts

```solidity
// Contracts with payable constructors
bytes memory bytecode = type(PayableVault).creationCode;

// Forward 1 ETH to constructor
address vault = factory.deploy{value: 1 ether}(salt, bytecode);
```

### Salt Namespacing

```solidity
// Each deployer can have their own namespace
bytes32 mySalt = factory.computeSalt(msg.sender, 0);  // First contract
bytes32 mySalt2 = factory.computeSalt(msg.sender, 1); // Second contract

// Different deployers get different salts even with same nonce
bytes32 theirSalt = factory.computeSalt(otherUser, 0);
assert(mySalt != theirSalt);
```

## Security Considerations

### ⚠️ Same Address ≠ Same Contract

Just because an address matches doesn't mean the contract is safe:

```solidity
// DANGEROUS: Attacker could deploy malicious contract to predicted address
// on a chain where the legitimate contract isn't deployed yet

// SAFE: Always verify bytecode hash matches expected
require(
    keccak256(address(deployed).code) == expectedCodeHash,
    "Unexpected bytecode"
);
```

### ⚠️ Constructor Arguments Affect Address

```solidity
// These deploy to DIFFERENT addresses:
abi.encodePacked(type(Token).creationCode, abi.encode("TokenA"));
abi.encodePacked(type(Token).creationCode, abi.encode("TokenB"));

// Changing ANY constructor arg changes the address
```

### ⚠️ Factory Address Must Match

For cross-chain same-address deployment:
- Factory must be at same address on all chains
- Use deterministic deployment for the factory itself
- Consider using established factories (Arachnid's 0x4e59...)

## Common Patterns

### Vanity Address Mining

```solidity
// Off-chain: find salt that produces desired address pattern
for (uint256 nonce = 0; ; nonce++) {
    bytes32 salt = keccak256(abi.encodePacked(deployer, nonce));
    address predicted = computeCreate2Address(factory, salt, bytecode);
    if (hasDesiredPattern(predicted)) {
        return salt; // Found it!
    }
}
```

### Counterfactual Wallets

```solidity
// 1. Compute wallet address
address wallet = factory.computeAddress(userSalt, walletBytecode);

// 2. User receives funds to `wallet` (not yet deployed!)

// 3. When user wants to transact, deploy wallet just-in-time
factory.deploy(userSalt, walletBytecode);

// 4. Wallet now exists with the received funds
```

## Gas Costs

| Operation | Approximate Gas |
|-----------|-----------------|
| `deploy` (minimal contract) | ~100k |
| `deploy` (typical ERC20) | ~500k |
| `computeAddress` | ~1k |
| `isDeployed` | ~2.6k |

## Testing

```bash
forge test
```

## Deployments

Deploy the factory itself using CREATE2 for cross-chain consistency:

```bash
# Use a deterministic deployer like Arachnid's factory
forge script script/Deploy.s.sol --broadcast
```

## Related

- [EIP-1014: Skinny CREATE2](https://eips.ethereum.org/EIPS/eip-1014)
- [Arachnid's Deterministic Deployment Proxy](https://github.com/Arachnid/deterministic-deployment-proxy)
- [Safe Singleton Factory](https://github.com/safe-global/safe-singleton-factory)

## License

MIT
