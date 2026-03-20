# ContribMesh

ContribMesh is a Clarity smart contract deployed on the Stacks blockchain that quantifies DAO-member contributions across code commits, forum activity, and working-group participation. Contribution scores are stored on-chain and can drive governance weight, reward distribution, or reputation badge systems.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Contribution Categories and Points](#contribution-categories-and-points)
- [Contract Functions](#contract-functions)
  - [Period Management](#period-management)
  - [Recorder Management](#recorder-management)
  - [Member Registration](#member-registration)
  - [Working-Group Management](#working-group-management)
  - [Contribution Recording](#contribution-recording)
  - [Score Decay](#score-decay)
  - [Read-Only Queries](#read-only-queries)
- [Error Codes](#error-codes)
- [Installation](#installation)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)

---

## Features

- **Multi-category contribution tracking** across six activity types: code commits, forum posts, forum replies, working-group participation, code reviews, and documentation.
- **Period-based scoring** with a configurable period length (in Stacks block height). Scores are bucketed per period and can be queried historically.
- **Lifetime cumulative scores** maintained per member alongside per-period scores.
- **10% score decay per period** applied to lifetime scores to reflect recency bias and reward sustained participation over one-time contributions.
- **Permissioned recording** via an authorized recorder role. Recorders act as off-chain oracles or admin accounts that submit verified contribution data on-chain.
- **Working groups** with on-chain membership tracking. Participation can only be recorded for members who have actively joined a group.
- **Self-sovereign registration** where any principal can register themselves as a DAO member.
- **Composable score output** suitable for downstream contracts that implement governance weight, token rewards, or badge minting.

---

## Architecture Overview

```
CONTRACT-OWNER (deployer)
    |
    |-- manages recorders (add/remove)
    |-- manages members (reactivate/deactivate)
    |-- manages working groups (deactivate)
    |-- sets period length
    |
RECORDERS (authorized oracles/admins)
    |
    |-- record contributions for registered members
    |-- create working groups
    |-- apply score decay
    |
MEMBERS (self-registered principals)
    |
    |-- join / leave working groups
    |-- deactivate own membership
```

Data is organized into three layers:

1. **Tally layer** (`contribution-tally`): raw units and points per member, per period, per category.
2. **Period layer** (`period-scores`): total points per member per period across all categories.
3. **Lifetime layer** (`lifetime-scores`): cumulative all-time points and count of active periods per member.

---

## Contribution Categories and Points

| Constant                  | ID | Points per Unit |
|---------------------------|----|-----------------|
| `CATEGORY-CODE-COMMIT`    | 1  | 50              |
| `CATEGORY-FORUM-POST`     | 2  | 10              |
| `CATEGORY-FORUM-REPLY`    | 3  | 5               |
| `CATEGORY-WORKING-GROUP`  | 4  | 30              |
| `CATEGORY-REVIEW`         | 5  | 20              |
| `CATEGORY-DOCUMENTATION`  | 6  | 15              |

A single `record-contribution` call accepts a maximum of **100 units** (`MAX-UNITS-PER-RECORD`). The points awarded equal `base-points * units`.

---

## Contract Functions

### Period Management

---

#### `try-advance-period`

```
(define-public (try-advance-period))
```

**Purpose:** Advances the internal period counter by one if enough blocks have elapsed since the current period started. The required number of blocks is defined by `period-length` (default: 1440 blocks, approximately one day on Stacks). Anyone may call this function; it is permissionless so that the period counter stays current without requiring owner intervention.

**Returns:** `(ok uint)` — the current period number (advanced or unchanged).

---

#### `set-period-length`

```
(define-public (set-period-length (blocks uint)))
```

**Purpose:** Updates the number of Stacks blocks that constitute one scoring period. Only the contract owner may call this.

**Parameters:**

| Name     | Type   | Description                        |
|----------|--------|------------------------------------|
| `blocks` | `uint` | New period length in block count. Must be greater than zero. |

**Returns:** `(ok uint)` — the new period length.

---

### Recorder Management

Recorders are trusted principals (admin wallets, off-chain oracles, automation scripts) authorized to submit contribution data. The deploying principal is automatically added as a recorder at contract initialization.

---

#### `add-recorder`

```
(define-public (add-recorder (recorder principal)))
```

**Purpose:** Grants recorder status to a principal. Only the contract owner may call this.

**Parameters:**

| Name       | Type        | Description                      |
|------------|-------------|----------------------------------|
| `recorder` | `principal` | Address to authorize as recorder. |

**Returns:** `(ok principal)` — the newly added recorder's address.

---

#### `remove-recorder`

```
(define-public (remove-recorder (recorder principal)))
```

**Purpose:** Revokes recorder status from a principal (sets `active` to `false`). Only the contract owner may call this.

**Parameters:**

| Name       | Type        | Description                         |
|------------|-------------|-------------------------------------|
| `recorder` | `principal` | Address to deauthorize as recorder. |

**Returns:** `(ok principal)` — the removed recorder's address.

---

### Member Registration

---

#### `register-member`

```
(define-public (register-member (display-name (string-ascii 64))))
```

**Purpose:** Registers the calling principal as a DAO member. Self-service; any principal can call this once. Initializes lifetime score to zero.

**Parameters:**

| Name           | Type               | Description                        |
|----------------|--------------------|------------------------------------|
| `display-name` | `(string-ascii 64)` | Human-readable name for the member. |

**Returns:** `(ok principal)` — the registered member's address.

---

#### `deactivate-member`

```
(define-public (deactivate-member (member principal)))
```

**Purpose:** Marks a member as inactive. Can be called by the member themselves or by the contract owner. Inactive members cannot receive contribution points.

**Parameters:**

| Name     | Type        | Description                 |
|----------|-------------|-----------------------------|
| `member` | `principal` | Address of the member to deactivate. |

**Returns:** `(ok principal)` — the deactivated member's address.

---

#### `reactivate-member`

```
(define-public (reactivate-member (member principal)))
```

**Purpose:** Restores an inactive member to active status. Only the contract owner may call this. The member must have previously been registered.

**Parameters:**

| Name     | Type        | Description                  |
|----------|-------------|------------------------------|
| `member` | `principal` | Address of the member to reactivate. |

**Returns:** `(ok principal)` — the reactivated member's address.

---

### Working-Group Management

---

#### `create-working-group`

```
(define-public (create-working-group (name (string-ascii 64)) (description (string-ascii 256))))
```

**Purpose:** Creates a new working group and assigns it an auto-incremented numeric ID. The owner or any authorized recorder may call this.

**Parameters:**

| Name          | Type                  | Description                             |
|---------------|-----------------------|-----------------------------------------|
| `name`        | `(string-ascii 64)`   | Short name for the working group.       |
| `description` | `(string-ascii 256)`  | Longer description of the group's focus. |

**Returns:** `(ok uint)` — the new group's ID.

---

#### `deactivate-working-group`

```
(define-public (deactivate-working-group (group-id uint)))
```

**Purpose:** Marks a working group as inactive. Only the contract owner may call this. Inactive groups cannot receive new participation records.

**Parameters:**

| Name       | Type   | Description          |
|------------|--------|----------------------|
| `group-id` | `uint` | ID of the working group to deactivate. |

**Returns:** `(ok uint)` — the deactivated group's ID.

---

#### `join-working-group`

```
(define-public (join-working-group (group-id uint)))
```

**Purpose:** Allows the calling principal to join an active working group. The caller must be a registered, active member. Each member can join a group only once.

**Parameters:**

| Name       | Type   | Description                    |
|------------|--------|--------------------------------|
| `group-id` | `uint` | ID of the working group to join. |

**Returns:** `(ok uint)` — the group ID joined.

---

#### `leave-working-group`

```
(define-public (leave-working-group (group-id uint)))
```

**Purpose:** Removes the calling principal from an active working group membership. The caller must currently be an active member of that group.

**Parameters:**

| Name       | Type   | Description                      |
|------------|--------|----------------------------------|
| `group-id` | `uint` | ID of the working group to leave. |

**Returns:** `(ok uint)` — the group ID left.

---

### Contribution Recording

All recording functions require the caller to be the contract owner or an authorized recorder. The target member must be registered and active. All functions ultimately delegate to `record-contribution`.

---

#### `record-contribution`

```
(define-public (record-contribution (member principal) (category uint) (units uint)))
```

**Purpose:** Core recording function. Adds contribution units to the specified category for a member in the current period, updating both the category tally and the aggregate period and lifetime scores.

**Parameters:**

| Name       | Type        | Description                                                  |
|------------|-------------|--------------------------------------------------------------|
| `member`   | `principal` | Address of the contributing member.                          |
| `category` | `uint`      | Category ID (1–6). See [Contribution Categories](#contribution-categories-and-points). |
| `units`    | `uint`      | Number of contribution units (1–100).                        |

**Returns:** `(ok uint)` — total points awarded for this call (`base-points * units`).

---

#### `record-code-commit`

```
(define-public (record-code-commit (member principal) (commits uint)))
```

**Purpose:** Convenience wrapper for `record-contribution` using `CATEGORY-CODE-COMMIT` (50 points per commit).

**Parameters:**

| Name      | Type        | Description                              |
|-----------|-------------|------------------------------------------|
| `member`  | `principal` | Address of the contributing member.      |
| `commits` | `uint`      | Number of commits to record (1–100).     |

**Returns:** `(ok uint)` — points awarded.

---

#### `record-forum-post`

```
(define-public (record-forum-post (member principal) (posts uint)))
```

**Purpose:** Convenience wrapper for `record-contribution` using `CATEGORY-FORUM-POST` (10 points per post).

**Parameters:**

| Name     | Type        | Description                          |
|----------|-------------|--------------------------------------|
| `member` | `principal` | Address of the contributing member.  |
| `posts`  | `uint`      | Number of forum posts to record (1–100). |

**Returns:** `(ok uint)` — points awarded.

---

#### `record-forum-reply`

```
(define-public (record-forum-reply (member principal) (replies uint)))
```

**Purpose:** Convenience wrapper for `record-contribution` using `CATEGORY-FORUM-REPLY` (5 points per reply).

**Parameters:**

| Name      | Type        | Description                            |
|-----------|-------------|----------------------------------------|
| `member`  | `principal` | Address of the contributing member.    |
| `replies` | `uint`      | Number of forum replies to record (1–100). |

**Returns:** `(ok uint)` — points awarded.

---

#### `record-working-group-participation`

```
(define-public (record-working-group-participation (member principal) (group-id uint) (sessions uint)))
```

**Purpose:** Records working-group attendance for a member. Unlike the generic wrapper, this function validates that the member is an active member of the specified group before recording points (30 points per session).

**Parameters:**

| Name       | Type        | Description                                           |
|------------|-------------|-------------------------------------------------------|
| `member`   | `principal` | Address of the contributing member.                   |
| `group-id` | `uint`      | ID of the working group the member attended.          |
| `sessions` | `uint`      | Number of sessions attended to record (1–100).        |

**Returns:** `(ok uint)` — points awarded.

---

#### `record-review`

```
(define-public (record-review (member principal) (reviews uint)))
```

**Purpose:** Convenience wrapper for `record-contribution` using `CATEGORY-REVIEW` (20 points per review).

**Parameters:**

| Name      | Type        | Description                               |
|-----------|-------------|-------------------------------------------|
| `member`  | `principal` | Address of the contributing member.       |
| `reviews` | `uint`      | Number of code reviews to record (1–100). |

**Returns:** `(ok uint)` — points awarded.

---

#### `record-documentation`

```
(define-public (record-documentation (member principal) (docs uint)))
```

**Purpose:** Convenience wrapper for `record-contribution` using `CATEGORY-DOCUMENTATION` (15 points per document).

**Parameters:**

| Name     | Type        | Description                                       |
|----------|-------------|---------------------------------------------------|
| `member` | `principal` | Address of the contributing member.               |
| `docs`   | `uint`      | Number of documentation contributions (1–100).    |

**Returns:** `(ok uint)` — points awarded.

---

### Score Decay

---

#### `apply-decay`

```
(define-public (apply-decay (member principal)))
```

**Purpose:** Applies a 10% decay to the member's lifetime score to model recency bias. The formula is `new-score = (lifetime-score * 9) / 10`. Also increments the member's `periods-active` counter. The owner or any authorized recorder may call this. It should be invoked once per member at the start of each new period, typically as part of a period-advancement workflow.

**Parameters:**

| Name     | Type        | Description                              |
|----------|-------------|------------------------------------------|
| `member` | `principal` | Address of the member to apply decay to. |

**Returns:** `(ok uint)` — the decayed lifetime score.

---

### Read-Only Queries

---

#### `get-current-period`

```
(define-read-only (get-current-period))
```

**Returns:** `(ok uint)` — the current period number.

---

#### `get-period-length`

```
(define-read-only (get-period-length))
```

**Returns:** `(ok uint)` — the configured period length in blocks.

---

#### `get-member-info`

```
(define-read-only (get-member-info (member principal)))
```

**Returns:** `(ok (optional { registered-at-block, registered-at-period, active, display-name }))` — member registration data, or `none` if not registered.

**Parameters:**

| Name     | Type        | Description            |
|----------|-------------|------------------------|
| `member` | `principal` | Address to query.      |

---

#### `get-period-score`

```
(define-read-only (get-period-score (member principal) (period uint)))
```

**Returns:** `(ok { total-points: uint })` — the member's total points for any historical period. Returns `{ total-points: u0 }` if no data exists.

**Parameters:**

| Name     | Type        | Description                  |
|----------|-------------|------------------------------|
| `member` | `principal` | Address to query.            |
| `period` | `uint`      | Period number to look up.    |

---

#### `get-current-period-score`

```
(define-read-only (get-current-period-score (member principal)))
```

**Returns:** `(ok { total-points: uint })` — the member's total points accumulated in the current period.

**Parameters:**

| Name     | Type        | Description       |
|----------|-------------|-------------------|
| `member` | `principal` | Address to query. |

---

#### `get-lifetime-score`

```
(define-read-only (get-lifetime-score (member principal)))
```

**Returns:** `(ok { total-points: uint, periods-active: uint })` — cumulative lifetime points and the number of periods the member has been active (incremented by `apply-decay`).

**Parameters:**

| Name     | Type        | Description       |
|----------|-------------|-------------------|
| `member` | `principal` | Address to query. |

---

#### `get-category-tally`

```
(define-read-only (get-category-tally (member principal) (period uint) (category uint)))
```

**Returns:** `(ok { units: uint, points: uint })` — the raw unit count and total points for a specific member, period, and category combination.

**Parameters:**

| Name       | Type        | Description                         |
|------------|-------------|-------------------------------------|
| `member`   | `principal` | Address to query.                   |
| `period`   | `uint`      | Period number to look up.           |
| `category` | `uint`      | Category ID (1–6) to look up.       |

---

#### `get-working-group`

```
(define-read-only (get-working-group (group-id uint)))
```

**Returns:** `(ok (optional { name, description, created-at-period, active }))` — working group metadata, or `none` if the ID does not exist.

**Parameters:**

| Name       | Type   | Description            |
|------------|--------|------------------------|
| `group-id` | `uint` | Working group ID.      |

---

#### `get-working-group-membership`

```
(define-read-only (get-working-group-membership (group-id uint) (member principal)))
```

**Returns:** `(ok (optional { joined-at-period, active }))` — membership record for a member in a working group, or `none` if the member has never joined.

**Parameters:**

| Name       | Type        | Description                  |
|------------|-------------|------------------------------|
| `group-id` | `uint`      | Working group ID.            |
| `member`   | `principal` | Address of the member.       |

---

#### `is-active-recorder`

```
(define-read-only (is-active-recorder (addr principal)))
```

**Returns:** `(ok bool)` — `true` if the address is an active authorized recorder.

**Parameters:**

| Name   | Type        | Description        |
|--------|-------------|--------------------|
| `addr` | `principal` | Address to check.  |

---

#### `is-active-member`

```
(define-read-only (is-active-member (addr principal)))
```

**Returns:** `(ok bool)` — `true` if the address is a registered, active member.

**Parameters:**

| Name   | Type        | Description        |
|--------|-------------|--------------------|
| `addr` | `principal` | Address to check.  |

---

#### `blocks-until-next-period`

```
(define-read-only (blocks-until-next-period))
```

**Returns:** `(ok uint)` — number of Stacks blocks remaining until the current period ends. Returns `u0` if the period is already eligible to advance.

---

## Error Codes

| Constant                       | Code  | Trigger Condition                                                    |
|--------------------------------|-------|----------------------------------------------------------------------|
| `ERR-NOT-AUTHORIZED`           | u100  | Caller lacks permission to execute the function.                     |
| `ERR-ALREADY-REGISTERED`       | u101  | `register-member` called for a principal that is already a member.   |
| `ERR-NOT-REGISTERED`           | u102  | Operation targets a principal that is not a registered member.       |
| `ERR-INVALID-AMOUNT`           | u103  | `units` is zero, exceeds `MAX-UNITS-PER-RECORD`, or `period-length` is zero. |
| `ERR-INVALID-CATEGORY`         | u104  | `category` is not in the range 1–6.                                  |
| `ERR-ALREADY-RECORDER`         | u106  | `add-recorder` called for a principal that is already an active recorder. |
| `ERR-NOT-RECORDER`             | u107  | `remove-recorder` called for a principal that is not an active recorder. |
| `ERR-WORKING-GROUP-NOT-FOUND`  | u110  | Operation references a working group that does not exist or is inactive. |
| `ERR-ALREADY-MEMBER`           | u111  | `join-working-group` called for a member who has already joined that group. |
| `ERR-NOT-MEMBER`               | u112  | Operation requires working-group membership that does not exist or is inactive. |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) 18+ (optional, for test scripts)
- Git

### Install Clarinet

```bash
# macOS via Homebrew
brew install clarinet

# Or via cargo
cargo install clarinet
```

Verify the installation:

```bash
clarinet --version
```

### Clone and Initialize the Project

```bash
git clone https://github.com/your-org/contribmesh.git
cd contribmesh

# Install project dependencies (if any JS tooling is used)
npm install
```

### Project Structure

```
contribmesh/
├── contracts/
│   └── contribmesh.clar       # Main contract source
├── tests/
│   └── contribmesh_test.ts    # Clarinet test suite
├── settings/
│   ├── Devnet.toml
│   ├── Testnet.toml
│   └── Mainnet.toml
├── Clarinet.toml
└── README.md
```

### Check the Contract

```bash
clarinet check
```

### Run Tests

```bash
clarinet test
```

### Launch the REPL

```bash
clarinet console
```

---

## Deployment

### Local Devnet

Start a local Stacks devnet instance and deploy all contracts defined in `Clarinet.toml`:

```bash
clarinet integrate
```

This launches a local Bitcoin node, Stacks node, and API server. The contract is deployed automatically from the configured deployer address.

### Testnet

1. Configure your deployer account mnemonic in `settings/Testnet.toml`.
2. Ensure the account holds sufficient STX for deployment fees.
3. Deploy:

```bash
clarinet deployments apply --testnet
```

Alternatively, use the Stacks CLI:

```bash
stx deploy_contract \
  contracts/contribmesh.clar \
  contribmesh \
  0 \
  <deployer-private-key> \
  --testnet
```

### Mainnet

1. Configure your deployer account mnemonic in `settings/Mainnet.toml`.
2. Review the contract thoroughly and audit before proceeding.
3. Deploy:

```bash
clarinet deployments apply --mainnet
```

After deployment, the contract address will follow the pattern:

```
<deployer-stacks-address>.contribmesh
```

Note the contract address; it will be needed for all subsequent interactions.

### Post-Deployment Bootstrap

The deployer principal is automatically registered as a recorder. Recommended post-deployment steps:

1. Add any additional oracle/admin recorders:

```clarity
(contract-call? .contribmesh add-recorder 'SP_ORACLE_ADDRESS)
```

2. Optionally adjust the period length if the default 1440-block period does not fit your DAO's cadence:

```clarity
(contract-call? .contribmesh set-period-length u2880)
```

3. Create the initial working groups:

```clarity
(contract-call? .contribmesh create-working-group "Engineering" "Core protocol development working group")
(contract-call? .contribmesh create-working-group "Governance" "Proposal drafting and voting coordination")
```

4. Announce the contract address to DAO members so they can self-register:

```clarity
(contract-call? .contribmesh register-member "alice.btc")
```

---

## Usage Examples

The following examples use the Clarinet console (`clarinet console`) against a local devnet.

### Register a Member

```clarity
(contract-call? .contribmesh register-member "alice")
```

### Record Contributions

```clarity
;; Record 3 code commits for a member
(contract-call? .contribmesh record-code-commit 'ST1MEMBER... u3)

;; Record 5 forum replies
(contract-call? .contribmesh record-forum-reply 'ST1MEMBER... u5)

;; Record 2 working-group sessions for group ID 1
(contract-call? .contribmesh record-working-group-participation 'ST1MEMBER... u1 u2)
```

### Advance the Period and Apply Decay

```clarity
;; Advance period if eligible
(contract-call? .contribmesh try-advance-period)

;; Apply decay to a member's lifetime score for the new period
(contract-call? .contribmesh apply-decay 'ST1MEMBER...)
```

### Query Scores

```clarity
;; Lifetime score
(contract-call? .contribmesh get-lifetime-score 'ST1MEMBER...)

;; Score for period 0
(contract-call? .contribmesh get-period-score 'ST1MEMBER... u0)

;; Code commit tally for the current period
(contract-call? .contribmesh get-category-tally 'ST1MEMBER... u0 u1)

;; Blocks remaining in the current period
(contract-call? .contribmesh blocks-until-next-period)
```

---

## License

Specify your license here (e.g., MIT, Apache 2.0).