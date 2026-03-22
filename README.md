# Script

Screenplay ownership and adaptation rights management on the Stacks blockchain. Script handles draft versioning, co-authorship splits with basis-point precision, and option agreements — all enforced on-chain with no intermediaries.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Contract Architecture](#contract-architecture)
  - [Constants](#constants)
  - [Data Structures](#data-structures)
- [Contract Functions](#contract-functions)
  - [Public Functions](#public-functions)
  - [Read-Only Functions](#read-only-functions)
- [Error Reference](#error-reference)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Overview

Script is a Clarity smart contract deployed on the Stacks blockchain that provides a decentralized registry for screenplays. Writers can register scripts with IPFS-linked draft documents, collaborate with co-authors under explicit revenue-share agreements, and enter into time-bounded option agreements with producers or studios. All ownership records, share allocations, and payment distributions are transparent and immutable on-chain.

---

## Features

- **Script Registration** — Register a screenplay with a title, logline, genre tag, and an IPFS content identifier pointing to the draft document.
- **Draft Versioning** — Submit up to 100 numbered draft revisions per script, each linked to its own IPFS document.
- **Co-Authorship Splits** — Add, update, and remove co-authors with basis-point share allocations. The primary author retains at least 1 basis point at all times.
- **Option Agreements** — Grant time-bounded options to producers specifying an option price, exercise price, adaptation type, and duration in Stacks blocks.
- **Automated Proceeds Distribution** — Option fees and exercise payments are split between the primary author and a co-author proceeds pool. The primary author can distribute co-author shares at any time.
- **Ownership Transfer** — Transfer primary authorship to another principal while the script is in active status.
- **Archiving** — Permanently archive a script to prevent further edits, options, or transfers.
- **Status Lifecycle** — Scripts move through well-defined states: Active, Optioned, Sold, and Archived.

---

## Contract Architecture

### Constants

**Script Status Values**

| Constant | Value | Meaning |
|---|---|---|
| `STATUS-ACTIVE` | `u1` | Script is available for editing and optioning |
| `STATUS-OPTIONED` | `u2` | An active option exists on the script |
| `STATUS-SOLD` | `u3` | Option has been exercised; rights transferred |
| `STATUS-ARCHIVED` | `u4` | Script has been permanently archived |

**Option Status Values**

| Constant | Value | Meaning |
|---|---|---|
| `OPTION-ACTIVE` | `u1` | Option is live and within its validity window |
| `OPTION-EXERCISED` | `u2` | Option was exercised and rights were acquired |
| `OPTION-EXPIRED` | `u3` | Option period elapsed without exercise |
| `OPTION-CANCELLED` | `u4` | Option was cancelled by either party |

**Adaptation Type Values**

| Constant | Value |
|---|---|
| `ADAPT-FEATURE-FILM` | `u1` |
| `ADAPT-TV-SERIES` | `u2` |
| `ADAPT-SHORT-FILM` | `u3` |
| `ADAPT-DOCUMENTARY` | `u4` |
| `ADAPT-STAGE` | `u5` |
| `ADAPT-DIGITAL` | `u6` |

**Operational Limits**

| Constant | Value | Description |
|---|---|---|
| `MAX-SHARES` | `u10000` | Total basis points representing 100% ownership |
| `MAX-DRAFTS` | `u100` | Maximum draft versions per script |
| `MIN-OPTION-BLOCKS` | `u144` | Minimum option duration (~1 day at 10 min/block) |

### Data Structures

**scripts** — Core screenplay record keyed by `script-id`.

| Field | Type | Description |
|---|---|---|
| `title` | `string-ascii 200` | Display name of the screenplay |
| `logline` | `string-ascii 500` | One-sentence summary |
| `genre` | `string-ascii 50` | Genre tag |
| `primary-author` | `principal` | Wallet address of the registering author |
| `registered-at` | `uint` | Stacks block height at registration |
| `current-draft` | `uint` | Number of the most recently submitted draft |
| `status` | `uint` | Current `STATUS-*` value |
| `total-shares-allocated` | `uint` | Sum of all co-author basis points |

**drafts** — Individual draft versions keyed by `(script-id, draft-number)`.

| Field | Type | Description |
|---|---|---|
| `ipfs-hash` | `string-ascii 100` | IPFS CID of the draft document |
| `submitted-by` | `principal` | Author who submitted this draft |
| `submitted-at` | `uint` | Block height of submission |
| `notes` | `string-ascii 300` | Revision notes |

**co-authorships** — Share allocations keyed by `(script-id, author)`.

| Field | Type | Description |
|---|---|---|
| `share-bps` | `uint` | Basis points allocated to this co-author |
| `added-at` | `uint` | Block height when added |
| `added-by` | `principal` | Who added this co-author |

**options** — Option agreement records keyed by `option-id`.

| Field | Type | Description |
|---|---|---|
| `script-id` | `uint` | Associated script |
| `optionee` | `principal` | Party holding the option |
| `option-price` | `uint` | Micro-STX to secure the option |
| `exercise-price` | `uint` | Micro-STX to acquire full rights |
| `period-blocks` | `uint` | Option validity duration in blocks |
| `start-block` | `uint` | Block height when option was granted |
| `end-block` | `uint` | Block height when option expires |
| `adaptation-type` | `uint` | `ADAPT-*` constant |
| `status` | `uint` | `OPTION-*` constant |
| `exercised-at` | `uint` | Block height of exercise (0 if not exercised) |

**pending-proceeds** — Co-author proceeds pool keyed by `(script-id, recipient)`.

| Field | Type | Description |
|---|---|---|
| `amount` | `uint` | Accumulated micro-STX awaiting distribution |

---

## Contract Functions

### Public Functions

---

#### `register-script`

Registers a new screenplay on-chain and records the initial draft (draft #1). Increments the global script counter and the caller's author-script count.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `title` | `string-ascii 200` | Screenplay title (must be at least 1 character) |
| `logline` | `string-ascii 500` | One-sentence premise |
| `genre` | `string-ascii 50` | Genre tag |
| `ipfs-hash` | `string-ascii 100` | IPFS CID of the initial draft document |
| `draft-notes` | `string-ascii 300` | Notes for draft #1 |

**Returns** `(ok uint)` — The newly assigned script ID.

**Authorization** Any principal.

---

#### `submit-draft`

Submits a new draft version for an existing script. Increments the script's `current-draft` counter.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `script-id` | `uint` | ID of the target script |
| `ipfs-hash` | `string-ascii 100` | IPFS CID of the new draft document |
| `draft-notes` | `string-ascii 300` | Revision notes |

**Returns** `(ok uint)` — The new draft number.

**Authorization** Primary author or any co-author. Script must be Active or Optioned. Maximum 100 drafts per script.

---

#### `add-co-author`

Adds a co-author to a script and assigns them a share in basis points. The primary author's implicit share is `10000 - total-shares-allocated`.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `script-id` | `uint` | ID of the target script |
| `co-author` | `principal` | Wallet address of the co-author to add |
| `share-bps` | `uint` | Basis points to allocate (1 – 9999) |

**Returns** `(ok true)` on success.

**Authorization** Primary author only. Script must be Active or Optioned. Total allocated shares must remain below 10000 after addition. Co-author must not already exist on this script.

---

#### `update-co-author-share`

Updates the basis-point allocation for an existing co-author. Recalculates the total allocated shares automatically.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `script-id` | `uint` | ID of the target script |
| `co-author` | `principal` | Wallet address of the co-author to update |
| `new-share-bps` | `uint` | New basis-point allocation (1 – 9999) |

**Returns** `(ok true)` on success.

**Authorization** Primary author only. Script must be Active or Optioned. New total must remain below 10000.

---

#### `remove-co-author`

Removes a co-author from a script entirely and releases their basis points back to the primary author's implicit share.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `script-id` | `uint` | ID of the target script |
| `co-author` | `principal` | Wallet address of the co-author to remove |

**Returns** `(ok true)` on success.

**Authorization** Primary author only. Script must be Active or Optioned. Co-author must exist on the script.

---

#### `grant-option`

Records an option agreement and sets the script status to Optioned. The optionee then calls `pay-option-fee` to complete the payment step. Only one active option is permitted per script at a time.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `script-id` | `uint` | ID of the script being optioned |
| `optionee` | `principal` | Party who will hold the option |
| `option-price` | `uint` | Micro-STX to be paid to secure the option |
| `exercise-price` | `uint` | Micro-STX to be paid to fully acquire rights |
| `period-blocks` | `uint` | Duration in Stacks blocks (minimum 144) |
| `adaptation-type` | `uint` | `ADAPT-*` constant (1 – 6) |

**Returns** `(ok uint)` — The newly assigned option ID.

**Authorization** Primary author only. Script must be Active. No existing active option on the script.

---

#### `pay-option-fee`

Called by the optionee to pay the `option-price` and formally secure the option. The primary author's proportional share is transferred immediately via STX. Co-author shares accumulate in the `pending-proceeds` pool for later distribution.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `option-id` | `uint` | ID of the option to pay for |

**Returns** `(ok true)` on success.

**Authorization** Optionee only. Option must be Active and within its validity window.

**Payment Logic**

```
primary-share-bps = 10000 - total-shares-allocated
primary-amount    = option-price * primary-share-bps / 10000
co-author-pool    = option-price - primary-amount
```

---

#### `exercise-option`

Called by the optionee to pay the `exercise-price` and acquire full adaptation rights. The primary author's share is transferred immediately. Co-author shares are added to the `pending-proceeds` pool. The script is marked Sold and the option is marked Exercised.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `option-id` | `uint` | ID of the option to exercise |

**Returns** `(ok true)` on success.

**Authorization** Optionee only. Option must be Active and within its validity window.

**Payment Logic** Identical proportional split to `pay-option-fee`, applied to `exercise-price`.

---

#### `expire-option`

Marks an option as Expired and restores the script to Active status. Can be called by anyone once the option's `end-block` has been reached.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `option-id` | `uint` | ID of the option to expire |

**Returns** `(ok true)` on success.

**Authorization** Any principal. Option must be Active and current block height must be at or beyond `end-block`.

---

#### `cancel-option`

Cancels an active option before it expires and restores the script to Active status. No STX refund is issued by the contract.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `option-id` | `uint` | ID of the option to cancel |

**Returns** `(ok true)` on success.

**Authorization** Primary author or optionee. Option must be Active.

---

#### `distribute-co-author-proceeds`

Transfers a co-author's proportional share of the `pending-proceeds` pool to them and reduces the pool balance. Because Clarity maps cannot be enumerated, this function must be called individually for each co-author.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `script-id` | `uint` | ID of the script |
| `co-author` | `principal` | Co-author to receive their share |

**Returns** `(ok uint)` — The micro-STX amount transferred.

**Authorization** Primary author only.

**Distribution Formula**

```
co-amount = pool-balance * co-author-share-bps / total-shares-allocated
```

---

#### `transfer-primary-authorship`

Transfers the primary author role to a new principal. The new principal begins accumulating the primary share from future payments.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `script-id` | `uint` | ID of the script |
| `new-author` | `principal` | Wallet address of the incoming primary author |

**Returns** `(ok true)` on success.

**Authorization** Primary author only. Script must be Active (not Optioned, Sold, or Archived). New author must differ from the current primary author.

---

#### `archive-script`

Permanently archives a script. Archived scripts cannot be edited, optioned, transferred, or un-archived.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `script-id` | `uint` | ID of the script to archive |

**Returns** `(ok true)` on success.

**Authorization** Primary author only. Script must be Active.

---

### Read-Only Functions

---

#### `get-script`

Returns the full script record for a given ID.

**Parameters** `script-id: uint`

**Returns** `(optional { title, logline, genre, primary-author, registered-at, current-draft, status, total-shares-allocated })`

---

#### `get-draft`

Returns a specific draft version record.

**Parameters** `script-id: uint`, `draft-number: uint`

**Returns** `(optional { ipfs-hash, submitted-by, submitted-at, notes })`

---

#### `get-latest-draft`

Returns the most recently submitted draft for a script.

**Parameters** `script-id: uint`

**Returns** `(optional { ipfs-hash, submitted-by, submitted-at, notes })`

---

#### `get-co-authorship`

Returns the co-authorship record for a specific author on a specific script.

**Parameters** `script-id: uint`, `author: principal`

**Returns** `(optional { share-bps, added-at, added-by })`

---

#### `get-primary-author-share`

Returns the primary author's implicit share in basis points, computed as `10000 - total-shares-allocated`.

**Parameters** `script-id: uint`

**Returns** `(optional uint)`

---

#### `get-option`

Returns a full option record by option ID.

**Parameters** `option-id: uint`

**Returns** `(optional { script-id, optionee, option-price, exercise-price, period-blocks, start-block, end-block, adaptation-type, status, exercised-at })`

---

#### `get-active-option`

Returns the currently active option record for a script, if one exists.

**Parameters** `script-id: uint`

**Returns** `(optional option-record)`

---

#### `get-script-option-count`

Returns the total number of option agreements ever created for a script.

**Parameters** `script-id: uint`

**Returns** `{ count: uint }`

---

#### `get-author-script-count`

Returns the number of scripts a principal is associated with (as primary author or co-author).

**Parameters** `author: principal`

**Returns** `{ count: uint }`

---

#### `get-pending-proceeds`

Returns the current balance of the proceeds pool for a given script and primary-author pair.

**Parameters** `script-id: uint`, `recipient: principal`

**Returns** `{ amount: uint }`

---

#### `is-option-valid`

Returns `true` if the specified option is Active and its `end-block` has not yet been reached.

**Parameters** `option-id: uint`

**Returns** `bool`

---

#### `get-next-script-id`

Returns the next script ID that will be assigned on the next `register-script` call. Useful for front-end pre-computation.

**Returns** `uint`

---

#### `get-next-option-id`

Returns the next option ID that will be assigned on the next `grant-option` call.

**Returns** `uint`

---

#### `get-script-summary`

A convenience bundle returning script metadata, a specific author's co-authorship record, the primary author's implicit share, the latest draft, and the active option in a single call.

**Parameters** `script-id: uint`, `author: principal`

**Returns**

```
{
  script:        (optional script-record),
  co-authorship: (optional co-authorship-record),
  primary-share: uint,
  latest-draft:  (optional draft-record),
  active-option: (optional option-record)
}
```

---

## Error Reference

| Code | Constant | Trigger Condition |
|---|---|---|
| `u100` | `ERR-NOT-AUTHORIZED` | Caller does not have permission to perform this action |
| `u101` | `ERR-SCRIPT-NOT-FOUND` | No script exists for the given script ID |
| `u102` | `ERR-DRAFT-NOT-FOUND` | No draft exists for the given (script-id, draft-number) |
| `u103` | `ERR-OPTION-NOT-FOUND` | No option exists for the given option ID |
| `u104` | `ERR-ALREADY-EXISTS` | Co-author already exists on this script |
| `u105` | `ERR-INVALID-SHARE` | Share value is zero, equals MAX-SHARES, or is out of range |
| `u106` | `ERR-SHARES-EXCEED-MAX` | Adding or updating the share would push total above 9999 bps |
| `u107` | `ERR-OPTION-EXPIRED` | Option's end-block has passed |
| `u108` | `ERR-OPTION-NOT-ACTIVE` | Option is not in Active status |
| `u109` | `ERR-OPTION-ALREADY-ACTIVE` | Script already has an active option |
| `u110` | `ERR-SCRIPT-OPTIONED` | Operation requires Active status; script is Optioned or Archived |
| `u111` | `ERR-INVALID-PERIOD` | Option period is below the minimum of 144 blocks |
| `u112` | `ERR-INVALID-PRICE` | Option or exercise price is zero, or adaptation type is out of range |
| `u113` | `ERR-INSUFFICIENT-FUNDS` | Calculated co-author distribution amount is zero |
| `u114` | `ERR-TRANSFER-FAILED` | STX transfer failed (insufficient balance or other STX error) |
| `u115` | `ERR-INVALID-TITLE` | Title string is empty |
| `u116` | `ERR-CO-AUTHOR-NOT-FOUND` | No co-authorship record exists for the given (script-id, author) |
| `u117` | `ERR-SELF-CO-AUTHOR` | Cannot add oneself as a co-author or transfer authorship to oneself |
| `u118` | `ERR-SCRIPT-SOLD` | Script is in Sold status; no further edits are permitted |
| `u119` | `ERR-DRAFT-LIMIT-REACHED` | Script has reached the 100-draft maximum |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for integration tests)
- [Stacks CLI](https://github.com/blockstack/stacks.js) (optional, for manual deployment)

### Clone and Initialize

```bash
git clone https://github.com/your-org/script-contract.git
cd script-contract
clarinet integrate
```

### Add the Contract to Your Clarinet Project

If you are adding Script to an existing Clarinet project, place `Script.clar` in the `contracts/` directory and register it in `Clarinet.toml`:

```toml
[contracts.Script]
path = "contracts/Script.clar"
clarity_version = 2
epoch = "2.5"
```

### Verify the Contract

```bash
clarinet check
```

A successful check produces no errors and confirms the contract syntax and type signatures are valid.

---

## Testing

### Run the Console

```bash
clarinet console
```

Within the console you can call any function directly:

```clarity
(contract-call? .Script register-script "My Screenplay" "A detective uncovers a conspiracy." "thriller" "QmExampleHash123" "Initial draft")
```

### Run Automated Tests

Place test files in the `tests/` directory using Vitest or Deno:

```bash
clarinet test
```

### Simnet Testing

Clarinet's simnet allows block-advancing, which is required to test option expiration logic:

```bash
clarinet console --simnet
```

Advance blocks within the console to simulate time passing:

```clarity
::advance_chain_tip 200
```

---

## Deployment

### Testnet Deployment

1. Configure your deployer account in `settings/Testnet.toml` with a funded STX address.

2. Deploy to the Stacks testnet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply -p deployments/default.testnet-plan.yaml
```

3. Confirm the deployment on the [Stacks Explorer (Testnet)](https://explorer.hiro.so/?chain=testnet) by searching for your deployer address.

### Mainnet Deployment

1. Ensure your deployer wallet holds sufficient STX to cover contract deployment fees. For a contract of this size, budget approximately 5 – 15 STX.

2. Generate a mainnet deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Review the generated plan in `deployments/default.mainnet-plan.yaml` and verify contract names and account references.

4. Apply the deployment:

```bash
clarinet deployments apply -p deployments/default.mainnet-plan.yaml
```

5. Confirm the contract is live on the [Stacks Explorer (Mainnet)](https://explorer.hiro.so/) and verify the `get-next-script-id` read-only function returns `u1`.

### Post-Deployment Checklist

- Verify all read-only functions return expected defaults for a fresh state.
- Call `register-script` with a test entry to confirm write access.
- Confirm the IPFS hash round-trip by retrieving the draft with `get-latest-draft`.
- If co-authors are involved, verify `get-primary-author-share` reflects the correct implicit share after each `add-co-author` call.

---

## Usage Examples

### Register a Script and Add a Co-Author

```clarity
;; Step 1: Register the screenplay
(contract-call? .Script register-script
  "Dissolution"
  "A forensic accountant discovers her firm has been laundering money for decades."
  "thriller"
  "QmYwAPJzv5CZsnA625s3Xf2nemtYgPpHdWEz79ojWnPbdG"
  "First complete draft."
)
;; Returns: (ok u1)

;; Step 2: Add a co-author with a 25% share (2500 basis points)
(contract-call? .Script add-co-author u1 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKQVX8X0G u2500)
;; Returns: (ok true)
```

### Grant and Exercise an Option

```clarity
;; Primary author grants a feature film option
(contract-call? .Script grant-option
  u1                           ;; script-id
  'SP3FBR2AGK5H9QBDH3EEN6DF8EK8JY7RX8QJ5SVTE  ;; optionee
  u500000000                   ;; option-price: 500 STX in micro-STX
  u5000000000                  ;; exercise-price: 5000 STX in micro-STX
  u4320                        ;; period-blocks: ~30 days
  u1                           ;; adaptation-type: ADAPT-FEATURE-FILM
)
;; Returns: (ok u1)

;; Optionee pays the option fee (called from optionee's wallet)
(contract-call? .Script pay-option-fee u1)
;; Returns: (ok true)

;; Optionee exercises within the option window
(contract-call? .Script exercise-option u1)
;; Returns: (ok true)
```

### Distribute Co-Author Proceeds

```clarity
;; Primary author distributes the co-author's share from the proceeds pool
(contract-call? .Script distribute-co-author-proceeds
  u1
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKQVX8X0G
)
;; Returns: (ok uint) where uint is the micro-STX amount sent
```

### Query Script State

```clarity
;; Get full summary for script #1 relative to a specific author
(contract-call? .Script get-script-summary u1 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKQVX8X0G)

;; Check whether an option is still valid
(contract-call? .Script is-option-valid u1)

;; Get primary author's current implicit share
(contract-call? .Script get-primary-author-share u1)
```

---

## Security Considerations

**Authorization boundaries** — All state-mutating functions explicitly verify `tx-sender` against the required role before proceeding. There is no delegated-call pattern and no administrative override once deployed.

**Integer arithmetic** — Share calculations use integer division which truncates. Minor rounding dust (at most 1 micro-STX per transaction) is absorbed by the primary author's payment rather than accumulating in an unclaimable pool.

**Single active option constraint** — The `script-active-option` map enforces that at most one option is active per script at any time. Granting a new option requires the prior option to have been cancelled, expired, or exercised first.

**No enumeration of co-authors** — Clarity does not support map iteration. Front-ends and callers must track co-author principals off-chain and call `distribute-co-author-proceeds` individually per co-author. Failing to distribute before a subsequent payment cycle does not lose funds — the pool accumulates until explicitly distributed.

**Option payment is not atomic with granting** — `grant-option` and `pay-option-fee` are separate transactions. During the window between the two calls the script is already in Optioned status and cannot receive a second option. If the optionee never calls `pay-option-fee`, the primary author may cancel the option via `cancel-option`.

**Immutability after Sold status** — Once a script reaches `STATUS-SOLD`, no draft submissions, co-author changes, or further options are possible. This is intentional and irreversible.

**IPFS hash integrity** — The contract stores IPFS CIDs as opaque strings. Validity of the CID format and accessibility of the referenced content are the responsibility of the calling application.

---

## License

MIT License. See `LICENSE` for full terms.