(define-constant ERR_NOT_AUTHORIZED (err u300))
(define-constant ERR_INSUFFICIENT_EMERGENCY_FUNDS (err u301))
(define-constant ERR_EMERGENCY_NOT_FOUND (err u302))
(define-constant ERR_ALREADY_APPROVED (err u303))
(define-constant ERR_INSUFFICIENT_APPROVALS (err u304))
(define-constant ERR_ALREADY_EXECUTED (err u305))
(define-constant ERR_INVALID_EMERGENCY_AMOUNT (err u306))

(define-constant EMERGENCY_FUND_LIMIT_PERCENT u10)
(define-constant MIN_REPUTATION_FOR_APPROVAL u7500)
(define-constant REQUIRED_APPROVALS u3)

(define-data-var emergency-fund-balance uint u0)
(define-data-var emergency-counter uint u0)

(define-map emergency-proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    reason: (string-ascii 300),
    amount: uint,
    recipient: principal,
    asset-type: (string-ascii 10),
    approvals: uint,
    executed: bool,
    created-block: uint
  }
)

(define-map emergency-approvals
  { emergency-id: uint, approver: principal }
  { approved: bool, reputation-at-approval: uint }
)

(define-public (allocate-emergency-fund (amount uint))
  (let (
    (total-pool-value (+ (contract-call? .DAO-Controlled-Investment-Pool get-total-staked-stx) 
                        (* (contract-call? .DAO-Controlled-Investment-Pool get-total-staked-btc) u2)))
    (max-emergency-allocation (/ (* total-pool-value EMERGENCY_FUND_LIMIT_PERCENT) u100))
    (current-emergency-funds (var-get emergency-fund-balance))
  )
    (asserts! (is-eq tx-sender (contract-call? .DAO-Controlled-Investment-Pool get-contract-owner-constant)) ERR_NOT_AUTHORIZED)
    (asserts! (<= (+ current-emergency-funds amount) max-emergency-allocation) ERR_INSUFFICIENT_EMERGENCY_FUNDS)
    (var-set emergency-fund-balance (+ current-emergency-funds amount))
    (ok amount)
  )
)
(define-public (create-emergency-proposal
  (title (string-ascii 100))
  (reason (string-ascii 300))
  (amount uint)
  (recipient principal)
  (asset-type (string-ascii 10))
)
  (let (
    (emergency-id (+ (var-get emergency-counter) u1))
    (proposer-reputation (contract-call? .reputation-system get-reputation-score tx-sender))
  )
    (asserts! (>= proposer-reputation MIN_REPUTATION_FOR_APPROVAL) ERR_NOT_AUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_EMERGENCY_AMOUNT)
    (asserts! (<= amount (var-get emergency-fund-balance)) ERR_INSUFFICIENT_EMERGENCY_FUNDS)
    
    (map-set emergency-proposals emergency-id {
      proposer: tx-sender,
      title: title,
      reason: reason,
      amount: amount,
      recipient: recipient,
      asset-type: asset-type,
      approvals: u0,
      executed: false,
      created-block: stacks-block-height
    })
    (var-set emergency-counter emergency-id)
    (ok emergency-id)
  )
)

(define-public (approve-emergency (emergency-id uint))
  (let (
    (emergency (unwrap! (map-get? emergency-proposals emergency-id) ERR_EMERGENCY_NOT_FOUND))
    (approver-reputation (contract-call? .reputation-system get-reputation-score tx-sender))
  )
    (asserts! (>= approver-reputation MIN_REPUTATION_FOR_APPROVAL) ERR_NOT_AUTHORIZED)
    (asserts! (is-none (map-get? emergency-approvals { emergency-id: emergency-id, approver: tx-sender })) ERR_ALREADY_APPROVED)
    (asserts! (not (get executed emergency)) ERR_ALREADY_EXECUTED)
    
    (map-set emergency-approvals 
      { emergency-id: emergency-id, approver: tx-sender }
      { approved: true, reputation-at-approval: approver-reputation }
    )
    
    (map-set emergency-proposals emergency-id 
      (merge emergency { approvals: (+ (get approvals emergency) u1) })
    )
    (ok true)
  )
)

(define-public (execute-emergency (emergency-id uint))
  (let (
    (emergency (unwrap! (map-get? emergency-proposals emergency-id) ERR_EMERGENCY_NOT_FOUND))
  )
    (asserts! (>= (get approvals emergency) REQUIRED_APPROVALS) ERR_INSUFFICIENT_APPROVALS)
    (asserts! (not (get executed emergency)) ERR_ALREADY_EXECUTED)
    
    (var-set emergency-fund-balance (- (var-get emergency-fund-balance) (get amount emergency)))
    (map-set emergency-proposals emergency-id (merge emergency { executed: true }))
    (ok true)
  )
)

(define-read-only (get-emergency-fund-balance)
  (var-get emergency-fund-balance)
)

(define-read-only (get-emergency-proposal (emergency-id uint))
  (map-get? emergency-proposals emergency-id)
)

(define-read-only (get-emergency-approval (emergency-id uint) (approver principal))
  (map-get? emergency-approvals { emergency-id: emergency-id, approver: approver })
)

(define-read-only (get-max-emergency-allocation)
  (let (
    (total-pool-value (+ (contract-call? .DAO-Controlled-Investment-Pool get-total-staked-stx) 
                        (* (contract-call? .DAO-Controlled-Investment-Pool get-total-staked-btc) u2)))
  )
    (/ (* total-pool-value EMERGENCY_FUND_LIMIT_PERCENT) u100)
  )
)
