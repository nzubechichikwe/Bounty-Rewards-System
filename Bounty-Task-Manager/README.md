# Task Bounty Platform Smart Contract

## Overview

A decentralized task bounty platform built on the Stacks blockchain. This smart contract enables users to create task-based bounties with STX rewards, allowing solvers to claim rewards upon completion. The platform includes built-in dispute resolution and bounty extension features.

## Features

- **Bounty Creation**: Create tasks with STX rewards held in escrow
- **Bounty Claiming**: Solvers can claim and complete bounties to earn rewards
- **Bounty Cancellation**: Creators can cancel unclaimed bounties and recover funds
- **Dispute Resolution**: Built-in dispute system with owner arbitration
- **Bounty Extensions**: Increase reward amounts for existing bounties
- **User Statistics**: Track bounties created, completed, and earnings
- **Secure Escrow**: Funds held safely in contract until completion or cancellation

## Contract Functions

### Public Functions

#### create-bounty
Creates a new bounty task with STX compensation.

**Parameters:**
- `task-description` (string-utf8 256): Description of the task
- `reward-amount` (uint): Amount of STX to reward the solver

**Returns:** Unique bounty identifier

**Requirements:**
- Description must not be empty
- Reward amount must be greater than 0
- Creator must have sufficient STX balance

#### claim-bounty-reward
Claim and complete a bounty to receive the reward.

**Parameters:**
- `bounty-id` (uint): Unique identifier of the bounty

**Returns:** Success status

**Requirements:**
- Bounty must exist and be available
- Bounty must not be already claimed
- Caller cannot claim their own bounty

#### revoke-bounty
Cancel an unclaimed bounty and return funds to creator.

**Parameters:**
- `bounty-id` (uint): Unique identifier of the bounty

**Returns:** Success status

**Requirements:**
- Caller must be the bounty creator
- Bounty must be available and unclaimed

#### initiate-dispute
Initiate a dispute for a claimed bounty.

**Parameters:**
- `bounty-id` (uint): Unique identifier of the bounty
- `dispute-reason` (string-utf8 256): Reason for the dispute

**Returns:** Success status

**Requirements:**
- Caller must be the bounty creator
- Bounty must be claimed
- No active dispute exists
- Dispute reason must not be empty

#### resolve-dispute
Resolve an active dispute (contract owner only).

**Parameters:**
- `bounty-id` (uint): Unique identifier of the bounty
- `award-to-solver` (bool): True to keep payment with solver, false to return to creator

**Returns:** Success status

**Requirements:**
- Caller must be contract owner
- Active dispute must exist

#### extend-bounty-reward
Add additional funds to increase an existing bounty reward.

**Parameters:**
- `bounty-id` (uint): Unique identifier of the bounty
- `additional-amount` (uint): Additional STX to add

**Returns:** Success status

**Requirements:**
- Caller must be the bounty creator
- Bounty must be available and unclaimed
- Additional amount must be greater than 0
- Creator must have sufficient balance

### Read-Only Functions

#### fetch-bounty-details
Retrieve complete details for a specific bounty.

**Parameters:**
- `bounty-id` (uint): Unique identifier of the bounty

**Returns:** Optional bounty record

#### fetch-total-bounty-count
Get the total number of bounties created on the platform.

**Returns:** Total bounty count

#### fetch-user-statistics
Retrieve statistics for a specific user.

**Parameters:**
- `user-address` (principal): User's principal address

**Returns:** Optional user statistics record including:
- Bounties created
- Bounties completed
- Total STX earned
- Total STX spent

#### fetch-available-bounties
Retrieve a list of available bounties.

**Parameters:**
- `maximum-results` (uint): Maximum number of bounties to return

**Returns:** List of available bounty records

## Data Structures

### Bounty Record
```
{
  creator-address: principal,
  task-description: (string-utf8 256),
  reward-amount: uint,
  available-for-claiming: bool,
  completed-by: (optional principal),
  timestamp-created: uint,
  timestamp-completed: (optional uint),
  has-active-dispute: bool,
  dispute-reason: (optional (string-utf8 256))
}
```

### User Statistics
```
{
  bounties-created: uint,
  bounties-completed: uint,
  total-earned: uint,
  total-spent: uint
}
```

## Error Codes

- `ERR-UNAUTHORIZED-ACCESS (u100)`: Caller lacks required permissions
- `ERR-INVALID-COMPENSATION-AMOUNT (u101)`: Reward amount must be positive
- `ERR-INSUFFICIENT-FUNDS (u102)`: Insufficient STX balance
- `ERR-BOUNTY-NOT-FOUND (u103)`: Bounty does not exist
- `ERR-BOUNTY-NOT-AVAILABLE (u104)`: Bounty is not available for claiming
- `ERR-BOUNTY-ALREADY-CLAIMED (u105)`: Bounty has been claimed
- `ERR-CANNOT-CLAIM-OWN-BOUNTY (u106)`: Creator cannot claim own bounty
- `ERR-INVALID-BOUNTY-IDENTIFIER (u107)`: Invalid bounty ID
- `ERR-EMPTY-DESCRIPTION (u108)`: Description cannot be empty
- `ERR-DISPUTE-ALREADY-EXISTS (u109)`: Active dispute exists
- `ERR-NO-ACTIVE-DISPUTE (u110)`: No active dispute found
- `ERR-BOUNTY-NOT-CLAIMED (u111)`: Bounty has not been claimed
- `ERR-INVALID-EXTENSION-AMOUNT (u112)`: Extension amount must be positive

## Usage Examples

### Creating a Bounty
```clarity
(contract-call? .bounty-platform create-bounty 
  u"Build a mobile app frontend" 
  u1000000)
```

### Claiming a Bounty
```clarity
(contract-call? .bounty-platform claim-bounty-reward u0)
```

### Extending a Bounty
```clarity
(contract-call? .bounty-platform extend-bounty-reward u0 u500000)
```

### Initiating a Dispute
```clarity
(contract-call? .bounty-platform initiate-dispute 
  u0 
  u"Task not completed as specified")
```