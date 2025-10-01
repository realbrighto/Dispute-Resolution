# Decentralized Dispute Resolution Protocol

A blockchain-based smart contract for trustless arbitration and dispute resolution on the Stacks blockchain. This protocol enables secure escrow management and impartial conflict resolution between parties through transparent, decentralized arbitration.

## Overview

The Decentralized Dispute Resolution Protocol provides a trustless platform where two parties can resolve disputes through a neutral arbitrator. The system manages escrow funds, collects evidence from both parties, and enforces arbitration decisions automatically through smart contract logic.

## Features

- **Secure Escrow Management**: Funds are locked in the contract until dispute resolution
- **Multi-Party Participation**: Support for claimant, respondent, and arbitrator roles
- **Evidence Collection System**: Both parties can submit up to 10 pieces of evidence per case
- **Deadline Enforcement**: Automated timeline management for evidence submission and arbitration
- **Multiple Outcome Types**: Support for claimant wins, respondent wins, or split decisions
- **Timeout Protection**: Automatic split resolution if arbitrator fails to decide within deadline
- **Configurable Fees**: Platform owner can adjust arbitration fees

## Contract Architecture

### Core Data Structures

**Dispute Cases**
- Case identification and counter
- Party principals (claimant, respondent, arbitrator)
- Escrow balance tracking
- Case status and lifecycle management
- Evidence and decision deadlines
- Verdict storage

**Case Evidence**
- Per-party evidence storage
- Support for up to 10 evidence items per party
- Evidence hash references (64 character ASCII strings)

### Status Lifecycle

1. **PENDING_ACCEPTANCE** (u1): Case created, awaiting respondent acceptance
2. **EVIDENCE_COLLECTION** (u2): Both parties can submit evidence
3. **ARBITRATION_REVIEW** (u3): Arbitrator reviews case and evidence
4. **RESOLVED** (u4): Final decision rendered and funds distributed
5. **CANCELLED** (u5): Case cancelled before acceptance

### Outcome Types

- **OUTCOME_CLAIMANT_WINS** (u1): Full escrow amount goes to claimant
- **OUTCOME_RESPONDENT_WINS** (u2): Full escrow amount goes to respondent
- **OUTCOME_SPLIT_DECISION** (u3): Escrow amount split equally between parties

## Public Functions

### Administrative Functions

#### update-platform-config
Updates the contract owner and arbitration fee.

**Parameters:**
- `new-owner` (principal): New contract owner address
- `new-fee` (uint): New arbitration fee (must be between 10 and 10,000 microSTX)

**Access:** Contract owner only

**Returns:** `(ok true)` on success

### Case Management Functions

#### create-dispute-case
Creates a new dispute case with escrow and arbitration setup.

**Parameters:**
- `defendant` (principal): Respondent's address
- `selected-arbitrator` (principal): Chosen arbitrator's address
- `escrow-amount` (uint): Amount to lock in escrow (microSTX)
- `evidence-period-blocks` (uint): Number of blocks for evidence collection (10-10,000)
- `review-period-blocks` (uint): Number of blocks for arbitration review (10-10,000)
- `description` (string-ascii 256): Case description

**Payment Required:** `escrow-amount + arbitration-fee`

**Returns:** `(ok case-id)` with the new case identifier

**Validations:**
- Escrow amount must be greater than 0
- Claimant, respondent, and arbitrator must all be different parties
- Evidence and review periods must be within valid ranges
- Description cannot be empty

#### accept-case
Respondent accepts participation in the dispute.

**Parameters:**
- `case-id` (uint): Case identifier

**Payment Required:** `arbitration-fee`

**Access:** Respondent only

**Returns:** `(ok true)` on success

**State Change:** PENDING_ACCEPTANCE → EVIDENCE_COLLECTION

#### submit-evidence
Submits evidence documentation for the case.

**Parameters:**
- `case-id` (uint): Case identifier
- `evidence-hash` (string-ascii 64): Evidence reference hash

**Access:** Claimant or respondent only

**Requirements:**
- Case must be in EVIDENCE_COLLECTION status
- Must be before evidence deadline
- Maximum 10 evidence items per party

**Returns:** `(ok true)` on success

#### begin-arbitration
Transitions case from evidence collection to arbitration review.

**Parameters:**
- `case-id` (uint): Case identifier

**Access:** Arbitrator, or anyone after evidence deadline

**State Change:** EVIDENCE_COLLECTION → ARBITRATION_REVIEW

**Returns:** `(ok true)` on success

#### submit-verdict
Arbitrator submits final decision and distributes funds.

**Parameters:**
- `case-id` (uint): Case identifier
- `decision` (uint): Outcome type (1, 2, or 3)

**Access:** Arbitrator only

**Fund Distribution:**
- **Claimant Wins:** Full escrow to claimant
- **Respondent Wins:** Full escrow to respondent
- **Split Decision:** Escrow split equally between parties
- Arbitrator receives both arbitration fees in all cases

**State Change:** ARBITRATION_REVIEW → RESOLVED

**Returns:** `(ok true)` on success

#### cancel-case
Cancels a pending case and refunds the claimant.

**Parameters:**
- `case-id` (uint): Case identifier

**Access:** Claimant only

**Requirements:**
- Case must be in PENDING_ACCEPTANCE status

**Refund:** `escrow-amount + arbitration-fee` returned to claimant

**State Change:** PENDING_ACCEPTANCE → CANCELLED

**Returns:** `(ok true)` on success

#### resolve-timeout
Resolves case with split decision when arbitrator misses deadline.

**Parameters:**
- `case-id` (uint): Case identifier

**Access:** Anyone (after decision deadline)

**Requirements:**
- Current block height must exceed decision deadline
- Case must be in ARBITRATION_REVIEW status

**Fund Distribution:**
- Escrow split equally between claimant and respondent
- Each party receives one arbitration fee back

**State Change:** ARBITRATION_REVIEW → RESOLVED

**Returns:** `(ok true)` on success

## Read-Only Functions

### get-case-details
Retrieves complete information for a specific case.

**Parameters:**
- `case-id` (uint): Case identifier

**Returns:** Case data map or `none` if case doesn't exist

### get-party-evidence
Retrieves all evidence submitted by a party for a case.

**Parameters:**
- `case-id` (uint): Case identifier
- `party` (principal): Party's address

**Returns:** List of evidence hashes or `none`

### get-arbitration-fee
Returns the current arbitration fee amount.

**Returns:** Current fee in microSTX

### get-contract-owner
Returns the current contract owner address.

**Returns:** Owner's principal address

### get-total-cases
Returns the total number of cases created.

**Returns:** Total case count

## Error Codes

- **ERR-UNAUTHORIZED** (u1001): Caller lacks permission for this operation
- **ERR-INVALID-PARAMETERS** (u1002): Invalid function parameters provided
- **ERR-CASE-NOT-FOUND** (u1003): Specified case does not exist
- **ERR-ALREADY-FINALIZED** (u1004): Case already finalized
- **ERR-INSUFFICIENT-FUNDS** (u1005): Insufficient STX balance for operation
- **ERR-INVALID-STATE-CHANGE** (u1006): Invalid status transition attempted
- **ERR-MISSING-DECISION** (u1007): Decision required but not provided
- **ERR-DEADLINE-NOT-MET** (u1008): Operation outside valid time window
- **ERR-INVALID-ARBITRATOR-ROLE** (u1009): Invalid arbitrator assignment
- **ERR-TRANSFER-FAILED** (u1010): STX transfer operation failed
- **ERR-INVALID-INPUT** (u1011): Invalid input parameter value
- **ERR-EVIDENCE-LIMIT-EXCEEDED** (u1012): Maximum evidence submissions reached

## Usage Example

### Creating a Dispute Case

```clarity
(contract-call? .dispute-resolution create-dispute-case
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7  ;; respondent
  'SP1XPPNF7YM0YQ4TJYJ6JD8HWFC99P8RJRWJ5M8KH  ;; arbitrator
  u1000000  ;; 1 STX escrow
  u144      ;; ~1 day for evidence (10 min blocks)
  u288      ;; ~2 days for decision
  "Payment dispute for freelance work"
)
```

### Accepting a Case

```clarity
(contract-call? .dispute-resolution accept-case u1)
```

### Submitting Evidence

```clarity
(contract-call? .dispute-resolution submit-evidence 
  u1 
  "QmX5jk9Y8hJZq3FnPvLX8wC7KxYqM9RtNb2WzDfG6HpU4V"
)
```

### Arbitrator Rendering Decision

```clarity
(contract-call? .dispute-resolution submit-verdict u1 u1)  ;; Claimant wins
```

## Security Considerations

### Access Control
- Only designated parties can perform specific actions
- Arbitrator cannot be the same as claimant or respondent
- Contract owner has limited administrative privileges

### Time-Based Protection
- Evidence deadlines prevent indefinite case duration
- Decision deadlines protect against arbitrator inaction
- Timeout mechanism ensures case resolution

### Fund Safety
- Escrow locked in contract until resolution
- All fund transfers validated before execution
- Failed transfers revert entire transaction

### Input Validation
- All parameters validated before processing
- Status transitions enforced through state machine
- Evidence limits prevent storage abuse

## Gas Optimization

- Efficient data structure design
- Minimal storage operations
- Optimized conditional logic
- Read-only functions for data retrieval