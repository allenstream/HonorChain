# HonorChain

Academic recognition protocol built on Stacks. HonorChain enables peer-scored reputation building and transparent, on-chain award distribution with reputation-weighted voting mechanics.

---

## Features

- **Scholar Registration** — Any principal can register a scholar profile with a display name, institution, and field of study.
- **Peer Scoring** — Registered scholars score one another on a 1–100 scale. Each scorer/subject pair is recorded permanently. Scores are averaged into a rolling reputation.
- **Reputation-Weighted Voting** — Award votes are weighted by the voter's reputation score, giving more influential voices to scholars with stronger peer endorsement.
- **Award Rounds** — Any registered scholar can create a funded award round with a configurable duration. Prize pools are held in the contract until finalization.
- **Transparent Finalization** — After the voting window closes, the contract deterministically selects the nominee with the highest cumulative weighted votes and transfers the net prize directly to the winner.
- **Protocol Fee** — A 2.5% fee is deducted from each prize pool at finalization and held on-chain for the contract owner to withdraw.
- **Read-Only Introspection** — Full suite of read-only functions for querying scholar profiles, scores, nominations, votes, award state, and protocol statistics.

---

## Contract Functions

### Scholar Registration

#### `register-scholar`
```
(register-scholar (display-name (string-ascii 64)) (institution (string-ascii 128)) (field-of-study (string-ascii 64)))
```
Registers the caller as a scholar. Each address may only register once. Returns `(ok true)` on success.

| Parameter | Type | Description |
|---|---|---|
| `display-name` | `string-ascii 64` | Public display name |
| `institution` | `string-ascii 128` | Academic or professional institution |
| `field-of-study` | `string-ascii 64` | Research or academic discipline |

---

#### `update-scholar-profile`
```
(update-scholar-profile (display-name (string-ascii 64)) (institution (string-ascii 128)) (field-of-study (string-ascii 64)))
```
Updates the caller's existing scholar profile. Caller must already be registered. Returns `(ok true)`.

---

### Peer Scoring

#### `score-peer`
```
(score-peer (subject principal) (score uint) (comment (string-ascii 256)))
```
Submits a reputation score for another registered scholar. Each scorer/subject pair is unique and permanent. Immediately recalculates the subject's reputation as an average of all received scores.

| Parameter | Type | Description |
|---|---|---|
| `subject` | `principal` | Address of the scholar being scored |
| `score` | `uint` | Integer from 1 to 100 inclusive |
| `comment` | `string-ascii 256` | Optional justification or feedback |

**Constraints:**
- Caller must be registered.
- Subject must be registered.
- Caller cannot score themselves.
- Score must be between `MIN-SCORE` (1) and `MAX-SCORE` (100).
- A given scorer/subject pair can only ever score once.

---

### Award Management

#### `create-award`
```
(create-award (title (string-ascii 128)) (description (string-ascii 512)) (prize-pool uint) (duration uint))
```
Creates a new award round. The caller transfers `prize-pool` microSTX into the contract at creation time. Returns `(ok award-id)`.

| Parameter | Type | Description |
|---|---|---|
| `title` | `string-ascii 128` | Award title |
| `description` | `string-ascii 512` | Award description and criteria |
| `prize-pool` | `uint` | Prize amount in microSTX (must be greater than 0) |
| `duration` | `uint` | Voting window length in blocks (minimum 144, approximately 1 day) |

---

#### `nominate-scholar`
```
(nominate-scholar (award-id uint) (nominee principal))
```
Nominates a registered scholar for an active award round. The nominator must hold at least `MIN-REP-TO-NOMINATE` (10) reputation. Each nominee can only be nominated once per award. Supports up to 50 nominees per award round. Returns `(ok true)`.

| Parameter | Type | Description |
|---|---|---|
| `award-id` | `uint` | ID of the target award round |
| `nominee` | `principal` | Address of the scholar being nominated |

---

#### `vote-for-nominee`
```
(vote-for-nominee (award-id uint) (nominee principal))
```
Casts a reputation-weighted vote for a nominated scholar. The caller's current reputation score is added to the nominee's cumulative weighted vote tally. Each registered scholar may vote once per award round. Caller must hold at least `MIN-REP-TO-VOTE` (5) reputation. Returns `(ok true)`.

| Parameter | Type | Description |
|---|---|---|
| `award-id` | `uint` | ID of the target award round |
| `nominee` | `principal` | Address of the nominated scholar to vote for |

---

#### `finalize-award`
```
(finalize-award (award-id uint))
```
Finalizes an award after the voting window has closed. Iterates over all nominees, selects the one with the highest cumulative weighted votes, deducts the protocol fee (2.5%), and transfers the net prize to the winner. The winner's `awards-won` counter is incremented. Can be called by any principal once the award's `closes-at` block has passed. Returns `(ok winner-principal)`.

| Parameter | Type | Description |
|---|---|---|
| `award-id` | `uint` | ID of the award round to finalize |

---

#### `withdraw-protocol-fees`
```
(withdraw-protocol-fees (recipient principal))
```
Transfers all accumulated protocol fees to the specified recipient. Callable only by the contract owner. Returns `(ok amount)`.

| Parameter | Type | Description |
|---|---|---|
| `recipient` | `principal` | Address to receive the accumulated fees |

---

### Read-Only Functions

| Function | Parameters | Returns |
|---|---|---|
| `get-scholar` | `(addr principal)` | Scholar profile tuple or `none` |
| `get-peer-score` | `(scorer principal) (subject principal)` | Score entry or `none` |
| `get-award` | `(award-id uint)` | Award tuple or `none` |
| `get-nomination` | `(award-id uint) (nominee principal)` | Nomination tuple or `none` |
| `get-vote` | `(award-id uint) (voter principal)` | Vote tuple or `none` |
| `get-nominee-at-index` | `(award-id uint) (index uint)` | Nominee entry at position or `none` |
| `get-scholar-reputation` | `(addr principal)` | Reputation score as `uint` |
| `is-award-active` | `(award-id uint)` | `true` if open and not finalized |
| `get-effective-payout` | `(prize-pool uint)` | Tuple with `gross`, `fee`, `net`, and `fee-bps` |
| `get-protocol-stats` | none | Tuple with `total-scholars`, `next-award-id`, `protocol-treasury`, `current-block` |

---

## Error Codes

| Constant | Code | Condition |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller is not the contract owner |
| `ERR-ALREADY-REGISTERED` | `u101` | Caller is already registered as a scholar |
| `ERR-NOT-REGISTERED` | `u102` | Caller or target is not a registered scholar |
| `ERR-INVALID-SCORE` | `u103` | Score is outside the 1–100 range |
| `ERR-SELF-SCORE` | `u104` | Caller attempted to score themselves |
| `ERR-ALREADY-SCORED` | `u105` | This scorer/subject pair has already been recorded |
| `ERR-AWARD-NOT-FOUND` | `u106` | No award exists with the given ID |
| `ERR-AWARD-CLOSED` | `u107` | Award has already been finalized or voting window has ended |
| `ERR-ALREADY-NOMINATED` | `u108` | Nominee is already nominated in this award round |
| `ERR-NOT-NOMINATED` | `u109` | Target is not nominated in this award round |
| `ERR-INSUFFICIENT-REP` | `u110` | Caller does not meet the minimum reputation threshold |
| `ERR-AWARD-ACTIVE` | `u111` | Award voting window has not yet closed |
| `ERR-ZERO-AMOUNT` | `u112` | Prize pool or fee amount is zero |
| `ERR-TRANSFER-FAILED` | `u113` | STX transfer failed |
| `ERR-INVALID-DURATION` | `u114` | Duration is below the minimum round duration |
| `ERR-NO-NOMINATIONS` | `u115` | Award has no nominations or no winner could be determined |

---

## Protocol Parameters

| Parameter | Value | Description |
|---|---|---|
| `MIN-SCORE` | `1` | Minimum peer score |
| `MAX-SCORE` | `100` | Maximum peer score |
| `MIN-REP-TO-NOMINATE` | `10` | Minimum reputation to nominate a scholar |
| `MIN-REP-TO-VOTE` | `5` | Minimum reputation to vote in an award round |
| `MIN-ROUND-DURATION` | `144 blocks` | Minimum award voting window (~1 day) |
| `PROTOCOL-FEE-BPS` | `250` | Protocol fee in basis points (2.5%) |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) v18 or later (for test runner, optional)

### Setup

1. Clone the repository:
   ```bash
   git clone https://github.com/your-org/honorchain
   cd honorchain
   ```

2. Install Clarinet by following the [official installation guide](https://docs.hiro.so/clarinet/getting-started):
   ```bash
   brew install clarinet
   ```
   Or using the binary from the [Clarinet releases page](https://github.com/hirosystems/clarinet/releases).

3. Verify installation:
   ```bash
   clarinet --version
   ```

4. Check the contract:
   ```bash
   clarinet check
   ```

5. Run the test suite:
   ```bash
   clarinet test
   ```

6. Launch a local REPL session for interactive testing:
   ```bash
   clarinet console
   ```

---

## Deployment

### Local Devnet

Start a local Stacks devnet environment with:
```bash
clarinet devnet start
```

This launches a local Bitcoin node, Stacks node, and the Stacks API with the contract pre-deployed according to `settings/Devnet.toml`.

### Testnet

1. Configure your deployer account in `settings/Testnet.toml` with a funded testnet address. Testnet STX can be obtained from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Deploy the contract:
   ```bash
   clarinet deployments apply --testnet
   ```

3. Confirm the deployment on the [Stacks Explorer](https://explorer.hiro.so/?chain=testnet).

### Mainnet

1. Ensure your deployer wallet in `settings/Mainnet.toml` is funded with sufficient STX to cover deployment fees.

2. Generate and review the deployment plan:
   ```bash
   clarinet deployments generate --mainnet
   ```

3. Apply the deployment:
   ```bash
   clarinet deployments apply --mainnet
   ```

4. Verify the contract on the [Stacks Explorer](https://explorer.hiro.so/).

---

## Usage Example

The following sequence illustrates a complete award lifecycle in the Clarinet REPL or a deployment script.

```clarity
;; Register two scholars
(contract-call? .honorchain register-scholar "Alice" "MIT" "Computer Science")
(contract-call? .honorchain register-scholar "Bob" "Stanford" "Mathematics")

;; Alice scores Bob
(contract-call? .honorchain score-peer 'ST2BOB... u85 "Excellent proof techniques")

;; Alice creates an award (prize pool: 1 STX = 1000000 microSTX, duration: 200 blocks)
(contract-call? .honorchain create-award "Best Paper 2026" "Awarded for outstanding original research" u1000000 u200)

;; Alice nominates Bob for award ID 1
(contract-call? .honorchain nominate-scholar u1 'ST2BOB...)

;; Alice votes for Bob in award ID 1
(contract-call? .honorchain vote-for-nominee u1 'ST2BOB...)

;; After block height passes closes-at, finalize the award
(contract-call? .honorchain finalize-award u1)
```

---

## License

MIT