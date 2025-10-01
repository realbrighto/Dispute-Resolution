;; Decentralized Dispute Resolution Protocol Smart Contract
;; A trustless arbitration platform enabling secure escrow management and impartial dispute resolution
;; Facilitates transparent conflict resolution between parties through blockchain-based escrow and arbitration

;; Error codes for access control and validation
(define-constant ERR-UNAUTHORIZED (err u1001))
(define-constant ERR-INVALID-PARAMETERS (err u1002))
(define-constant ERR-CASE-NOT-FOUND (err u1003))
(define-constant ERR-ALREADY-FINALIZED (err u1004))
(define-constant ERR-INSUFFICIENT-FUNDS (err u1005))
(define-constant ERR-INVALID-STATE-CHANGE (err u1006))
(define-constant ERR-MISSING-DECISION (err u1007))
(define-constant ERR-DEADLINE-NOT-MET (err u1008))
(define-constant ERR-INVALID-ARBITRATOR-ROLE (err u1009))
(define-constant ERR-TRANSFER-FAILED (err u1010))
(define-constant ERR-INVALID-INPUT (err u1011))
(define-constant ERR-EVIDENCE-LIMIT-EXCEEDED (err u1012))

;; Platform configuration variables
(define-data-var contract-owner principal tx-sender)
(define-data-var case-counter uint u0)
(define-data-var arbitration-fee uint u100)

;; Case lifecycle status constants
(define-constant STATUS-PENDING-ACCEPTANCE u1)
(define-constant STATUS-EVIDENCE-COLLECTION u2)
(define-constant STATUS-ARBITRATION-REVIEW u3)
(define-constant STATUS-RESOLVED u4)
(define-constant STATUS-CANCELLED u5)

;; Arbitration outcome constants
(define-constant OUTCOME-CLAIMANT-WINS u1)
(define-constant OUTCOME-RESPONDENT-WINS u2)
(define-constant OUTCOME-SPLIT-DECISION u3)

;; Core dispute case data structure
(define-map dispute-cases
  uint
  {
    claimant: principal,
    respondent: principal,
    arbitrator: principal,
    escrow-balance: uint,
    case-status: uint,
    verdict: (optional uint),
    evidence-deadline: uint,
    decision-deadline: uint,
    case-description: (string-ascii 256)
  }
)

;; Evidence storage per case and party
(define-map case-evidence
  { case-id: uint, party: principal }
  (list 10 (string-ascii 64))
)

;; Updates platform configuration including owner and fees
(define-public (update-platform-config (new-owner principal) (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED)
    (asserts! (not (is-eq new-owner 'SP000000000000000000002Q6VF78)) ERR-INVALID-INPUT)
    (asserts! (and (>= new-fee u10) (<= new-fee u10000)) ERR-INVALID-INPUT)
    (var-set contract-owner new-owner)
    (var-set arbitration-fee new-fee)
    (ok true)
  )
)

;; Creates a new dispute case with escrow and arbitration setup
(define-public (create-dispute-case 
  (defendant principal) 
  (selected-arbitrator principal)
  (escrow-amount uint)
  (evidence-period-blocks uint)
  (review-period-blocks uint)
  (description (string-ascii 256))
)
  (let 
    (
      (case-id (+ (var-get case-counter) u1))
      (total-payment (+ escrow-amount (var-get arbitration-fee)))
      (current-block block-height)
    )
    (asserts! (> escrow-amount u0) ERR-INSUFFICIENT-FUNDS)
    (asserts! (not (is-eq tx-sender defendant)) ERR-INVALID-PARAMETERS)
    (asserts! (not (is-eq tx-sender selected-arbitrator)) ERR-INVALID-ARBITRATOR-ROLE)
    (asserts! (not (is-eq defendant selected-arbitrator)) ERR-INVALID-ARBITRATOR-ROLE)
    (asserts! (and (>= evidence-period-blocks u10) (<= evidence-period-blocks u10000)) ERR-INVALID-INPUT)
    (asserts! (and (>= review-period-blocks u10) (<= review-period-blocks u10000)) ERR-INVALID-INPUT)
    (asserts! (> (len description) u0) ERR-INVALID-INPUT)
    
    (let
      (
        (evidence-cutoff (+ current-block evidence-period-blocks))
        (decision-cutoff (+ evidence-cutoff review-period-blocks))
      )
      (asserts! (is-ok (stx-transfer? total-payment tx-sender (as-contract tx-sender))) ERR-INSUFFICIENT-FUNDS)
      
      (map-set dispute-cases case-id {
        claimant: tx-sender,
        respondent: defendant,
        arbitrator: selected-arbitrator,
        escrow-balance: escrow-amount,
        case-status: STATUS-PENDING-ACCEPTANCE,
        verdict: none,
        evidence-deadline: evidence-cutoff,
        decision-deadline: decision-cutoff,
        case-description: description
      })
      
      (var-set case-counter case-id)
      (ok case-id)
    )
  )
)

;; Allows respondent to accept participation in the dispute
(define-public (accept-case (case-id uint))
  (let 
    (
      (case-data (unwrap! (map-get? dispute-cases case-id) ERR-CASE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get respondent case-data)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get case-status case-data) STATUS-PENDING-ACCEPTANCE) ERR-INVALID-STATE-CHANGE)
    (asserts! (is-ok (stx-transfer? (var-get arbitration-fee) tx-sender (as-contract tx-sender))) ERR-INSUFFICIENT-FUNDS)
    
    (map-set dispute-cases case-id (merge case-data { case-status: STATUS-EVIDENCE-COLLECTION }))
    (ok true)
  )
)

;; Submits evidence documentation for the case
(define-public (submit-evidence (case-id uint) (evidence-hash (string-ascii 64)))
  (let 
    (
      (case-data (unwrap! (map-get? dispute-cases case-id) ERR-CASE-NOT-FOUND))
    )
    (asserts! (or 
      (is-eq tx-sender (get claimant case-data)) 
      (is-eq tx-sender (get respondent case-data))
    ) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get case-status case-data) STATUS-EVIDENCE-COLLECTION) ERR-INVALID-STATE-CHANGE)
    (asserts! (<= block-height (get evidence-deadline case-data)) ERR-DEADLINE-NOT-MET)
    (asserts! (> (len evidence-hash) u0) ERR-INVALID-INPUT)
    
    (let
      (
        (current-evidence (default-to (list) (map-get? case-evidence { case-id: case-id, party: tx-sender })))
      )
      (asserts! (< (len current-evidence) u10) ERR-EVIDENCE-LIMIT-EXCEEDED)
      
      (map-set case-evidence 
        { case-id: case-id, party: tx-sender } 
        (unwrap! (as-max-len? (append current-evidence evidence-hash) u10) ERR-EVIDENCE-LIMIT-EXCEEDED)
      )
      (ok true)
    )
  )
)

;; Transitions case from evidence collection to arbitration review
(define-public (begin-arbitration (case-id uint))
  (let 
    (
      (case-data (unwrap! (map-get? dispute-cases case-id) ERR-CASE-NOT-FOUND))
    )
    (asserts! (or 
      (> block-height (get evidence-deadline case-data))
      (is-eq tx-sender (get arbitrator case-data))
    ) ERR-DEADLINE-NOT-MET)
    (asserts! (is-eq (get case-status case-data) STATUS-EVIDENCE-COLLECTION) ERR-INVALID-STATE-CHANGE)
    
    (map-set dispute-cases case-id (merge case-data { case-status: STATUS-ARBITRATION-REVIEW }))
    (ok true)
  )
)

;; Arbitrator submits final decision and distributes funds
(define-public (submit-verdict (case-id uint) (decision uint))
  (let 
    (
      (case-data (unwrap! (map-get? dispute-cases case-id) ERR-CASE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get arbitrator case-data)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get case-status case-data) STATUS-ARBITRATION-REVIEW) ERR-INVALID-STATE-CHANGE)
    (asserts! (or 
      (is-eq decision OUTCOME-CLAIMANT-WINS)
      (is-eq decision OUTCOME-RESPONDENT-WINS)
      (is-eq decision OUTCOME-SPLIT-DECISION)
    ) ERR-INVALID-STATE-CHANGE)
    
    (map-set dispute-cases case-id (merge case-data { 
      case-status: STATUS-RESOLVED,
      verdict: (some decision)
    }))
    
    (let
      (
        (plaintiff (get claimant case-data))
        (defendant (get respondent case-data))
        (escrowed-funds (get escrow-balance case-data))
        (half-amount (/ escrowed-funds u2))
      )
      (if (is-eq decision OUTCOME-CLAIMANT-WINS)
        (asserts! (is-ok (as-contract (stx-transfer? escrowed-funds tx-sender plaintiff))) ERR-TRANSFER-FAILED)
        (if (is-eq decision OUTCOME-RESPONDENT-WINS)
          (asserts! (is-ok (as-contract (stx-transfer? escrowed-funds tx-sender defendant))) ERR-TRANSFER-FAILED)
          (begin
            (asserts! (is-ok (as-contract (stx-transfer? half-amount tx-sender plaintiff))) ERR-TRANSFER-FAILED)
            (asserts! (is-ok (as-contract (stx-transfer? half-amount tx-sender defendant))) ERR-TRANSFER-FAILED)
          )
        )
      )
      (asserts! (is-ok (as-contract (stx-transfer? (* (var-get arbitration-fee) u2) tx-sender (get arbitrator case-data)))) ERR-TRANSFER-FAILED)
      (ok true)
    )
  )
)

;; Cancels a pending case and refunds the claimant
(define-public (cancel-case (case-id uint))
  (let 
    (
      (case-data (unwrap! (map-get? dispute-cases case-id) ERR-CASE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get claimant case-data)) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get case-status case-data) STATUS-PENDING-ACCEPTANCE) ERR-INVALID-STATE-CHANGE)
    
    (map-set dispute-cases case-id (merge case-data { case-status: STATUS-CANCELLED }))
    (asserts! (is-ok (as-contract (stx-transfer? (+ (get escrow-balance case-data) (var-get arbitration-fee)) tx-sender (get claimant case-data)))) ERR-TRANSFER-FAILED)
    (ok true)
  )
)

;; Resolves case with split decision when arbitrator misses deadline
(define-public (resolve-timeout (case-id uint))
  (let 
    (
      (case-data (unwrap! (map-get? dispute-cases case-id) ERR-CASE-NOT-FOUND))
    )
    (asserts! (> block-height (get decision-deadline case-data)) ERR-DEADLINE-NOT-MET)
    (asserts! (is-eq (get case-status case-data) STATUS-ARBITRATION-REVIEW) ERR-INVALID-STATE-CHANGE)
    
    (map-set dispute-cases case-id (merge case-data { 
      case-status: STATUS-RESOLVED,
      verdict: (some OUTCOME-SPLIT-DECISION)
    }))
    
    (let 
      (
        (total-funds (get escrow-balance case-data))
        (split-amount (/ total-funds u2))
        (plaintiff (get claimant case-data))
        (defendant (get respondent case-data))
      )
      (asserts! (is-ok (as-contract (stx-transfer? split-amount tx-sender plaintiff))) ERR-TRANSFER-FAILED)
      (asserts! (is-ok (as-contract (stx-transfer? split-amount tx-sender defendant))) ERR-TRANSFER-FAILED)
      (asserts! (is-ok (as-contract (stx-transfer? (var-get arbitration-fee) tx-sender plaintiff))) ERR-TRANSFER-FAILED)
      (asserts! (is-ok (as-contract (stx-transfer? (var-get arbitration-fee) tx-sender defendant))) ERR-TRANSFER-FAILED)
      (ok true)
    )
  )
)

;; Retrieves complete information for a specific case
(define-read-only (get-case-details (case-id uint))
  (map-get? dispute-cases case-id)
)

;; Retrieves all evidence submitted by a party for a case
(define-read-only (get-party-evidence (case-id uint) (party principal))
  (map-get? case-evidence { case-id: case-id, party: party })
)

;; Returns the current arbitration fee amount
(define-read-only (get-arbitration-fee)
  (var-get arbitration-fee)
)

;; Returns the current contract owner address
(define-read-only (get-contract-owner)
  (var-get contract-owner)
)

;; Returns the total number of cases created
(define-read-only (get-total-cases)
  (var-get case-counter)
)