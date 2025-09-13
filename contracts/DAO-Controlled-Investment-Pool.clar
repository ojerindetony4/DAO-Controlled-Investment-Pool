(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_INSUFFICIENT_BALANCE (err u101))
(define-constant ERR_INVALID_AMOUNT (err u102))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u103))
(define-constant ERR_VOTING_ENDED (err u104))
(define-constant ERR_VOTING_ACTIVE (err u105))
(define-constant ERR_ALREADY_VOTED (err u106))
(define-constant ERR_PROPOSAL_NOT_PASSED (err u107))
(define-constant ERR_ALREADY_EXECUTED (err u108))
(define-constant ERR_INSUFFICIENT_VOTES (err u109))

(define-data-var proposal-counter uint u0)
(define-data-var total-staked-stx uint u0)
(define-data-var total-staked-btc uint u0)
(define-data-var voting-period uint u1440)

(define-constant ERR_CANNOT_DELEGATE_TO_SELF (err u110))
(define-constant ERR_DELEGATION_NOT_FOUND (err u111))

(define-map user-stx-balance principal uint)
(define-map user-btc-balance principal uint)
(define-map user-voting-power principal uint)

(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    amount: uint,
    recipient: principal,
    asset-type: (string-ascii 10),
    votes-for: uint,
    votes-against: uint,
    start-block: uint,
    end-block: uint,
    executed: bool,
    passed: bool
  }
)

(define-map user-votes
  { proposal-id: uint, voter: principal }
  { vote: bool, power: uint }
)

(define-public (stake-stx (amount uint))
  (begin
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (let ((current-balance (default-to u0 (map-get? user-stx-balance tx-sender))))
      (map-set user-stx-balance tx-sender (+ current-balance amount))
      (var-set total-staked-stx (+ (var-get total-staked-stx) amount))
      (update-voting-power tx-sender)
      (ok amount)
    )
  )
)

(define-public (stake-btc (amount uint))
  (begin
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (let ((current-balance (default-to u0 (map-get? user-btc-balance tx-sender))))
      (map-set user-btc-balance tx-sender (+ current-balance amount))
      (var-set total-staked-btc (+ (var-get total-staked-btc) amount))
      (update-voting-power tx-sender)
      (ok amount)
    )
  )
)

(define-public (unstake-stx (amount uint))
  (let ((current-balance (default-to u0 (map-get? user-stx-balance tx-sender))))
    (asserts! (>= current-balance amount) ERR_INSUFFICIENT_BALANCE)
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
    (map-set user-stx-balance tx-sender (- current-balance amount))
    (var-set total-staked-stx (- (var-get total-staked-stx) amount))
    (update-voting-power tx-sender)
    (ok amount)
  )
)

(define-public (unstake-btc (amount uint))
  (let ((current-balance (default-to u0 (map-get? user-btc-balance tx-sender))))
    (asserts! (>= current-balance amount) ERR_INSUFFICIENT_BALANCE)
    (map-set user-btc-balance tx-sender (- current-balance amount))
    (var-set total-staked-btc (- (var-get total-staked-btc) amount))
    (update-voting-power tx-sender)
    (ok amount)
  )
)

(define-private (update-voting-power (user principal))
  (let (
    (stx-balance (default-to u0 (map-get? user-stx-balance user)))
    (btc-balance (default-to u0 (map-get? user-btc-balance user)))
    (total-power (+ stx-balance (* btc-balance u2)))
  )
    (map-set user-voting-power user total-power)
    total-power
  )
)

(define-public (create-proposal 
  (title (string-ascii 100))
  (description (string-ascii 500))
  (amount uint)
  (recipient principal)
  (asset-type (string-ascii 10))
)
  (let (
    (proposal-id (+ (var-get proposal-counter) u1))
    (current-block stacks-block-height)
    (end-block (+ current-block (var-get voting-period)))
  )
    (asserts! (> (default-to u0 (map-get? user-voting-power tx-sender)) u0) ERR_NOT_AUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (map-set proposals proposal-id {
      proposer: tx-sender,
      title: title,
      description: description,
      amount: amount,
      recipient: recipient,
      asset-type: asset-type,
      votes-for: u0,
      votes-against: u0,
      start-block: current-block,
      end-block: end-block,
      executed: false,
      passed: false
    })
    (var-set proposal-counter proposal-id)
    (ok proposal-id)
  )
)
(define-public (vote (proposal-id uint) (support bool))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    (voter-power (default-to u0 (map-get? user-voting-power tx-sender)))
    (current-block stacks-block-height)
  )
    (asserts! (> voter-power u0) ERR_NOT_AUTHORIZED)
    (asserts! (<= current-block (get end-block proposal)) ERR_VOTING_ENDED)
    (asserts! (is-none (map-get? user-votes { proposal-id: proposal-id, voter: tx-sender })) ERR_ALREADY_VOTED)
    
    (map-set user-votes 
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: support, power: voter-power }
    )
    
    (if support
      (map-set proposals proposal-id 
        (merge proposal { votes-for: (+ (get votes-for proposal) voter-power) })
      )
      (map-set proposals proposal-id 
        (merge proposal { votes-against: (+ (get votes-against proposal) voter-power) })
      )
    )
    (ok true)
  )
)

(define-public (finalize-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    (current-block stacks-block-height)
    (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
    (quorum-threshold (/ (+ (var-get total-staked-stx) (* (var-get total-staked-btc) u2)) u4))
  )
    (asserts! (> current-block (get end-block proposal)) ERR_VOTING_ACTIVE)
    (asserts! (not (get executed proposal)) ERR_ALREADY_EXECUTED)
    (asserts! (>= total-votes quorum-threshold) ERR_INSUFFICIENT_VOTES)
    
    (let ((passed (> (get votes-for proposal) (get votes-against proposal))))
      (map-set proposals proposal-id (merge proposal { passed: passed }))
      (unwrap-panic (contract-call? .reputation-system update-proposal-reputation proposal-id (get proposer proposal) passed))
      (ok passed)
    )
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
  )
    (asserts! (get passed proposal) ERR_PROPOSAL_NOT_PASSED)
    (asserts! (not (get executed proposal)) ERR_ALREADY_EXECUTED)
    
    (try! (if (is-eq (get asset-type proposal) "STX")
      (as-contract (stx-transfer? (get amount proposal) tx-sender (get recipient proposal)))
      (ok true)
    ))
    
    (map-set proposals proposal-id (merge proposal { executed: true }))
    (ok true)
  )
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-user-stx-balance (user principal))
  (default-to u0 (map-get? user-stx-balance user))
)

(define-read-only (get-user-btc-balance (user principal))
  (default-to u0 (map-get? user-btc-balance user))
)

(define-read-only (get-user-voting-power (user principal))
  (default-to u0 (map-get? user-voting-power user))
)

(define-read-only (get-total-staked-stx)
  (var-get total-staked-stx)
)

(define-read-only (get-total-staked-btc)
  (var-get total-staked-btc)
)

(define-read-only (get-proposal-count)
  (var-get proposal-counter)
)

(define-read-only (get-user-vote (proposal-id uint) (voter principal))
  (map-get? user-votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (is-voting-active (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal (<= stacks-block-height (get end-block proposal))
    false
  )
)

(define-public (set-voting-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set voting-period new-period)
    (ok new-period)
  )
)


(define-map user-delegates principal principal)
(define-map delegate-power principal uint)

(define-public (delegate-voting-power (delegate principal))
  (begin
    (asserts! (not (is-eq tx-sender delegate)) ERR_CANNOT_DELEGATE_TO_SELF)
    (let (
      (current-power (default-to u0 (map-get? user-voting-power tx-sender)))
      (old-delegate (map-get? user-delegates tx-sender))
    )
      (asserts! (> current-power u0) ERR_NOT_AUTHORIZED)
      (match old-delegate
        old-del (map-set delegate-power old-del 
          (- (default-to u0 (map-get? delegate-power old-del)) current-power))
        true
      )
      (map-set user-delegates tx-sender delegate)
      (map-set delegate-power delegate 
        (+ (default-to u0 (map-get? delegate-power delegate)) current-power))
      (ok delegate)
    )
  )
)

(define-public (revoke-delegation)
  (let (
    (current-power (default-to u0 (map-get? user-voting-power tx-sender)))
    (delegate (unwrap! (map-get? user-delegates tx-sender) ERR_DELEGATION_NOT_FOUND))
  )
    (map-delete user-delegates tx-sender)
    (map-set delegate-power delegate 
      (- (default-to u0 (map-get? delegate-power delegate)) current-power))
    (ok true)
  )
)

(define-private (get-effective-voting-power (user principal))
  (let (
    (own-power (default-to u0 (map-get? user-voting-power user)))
    (delegated-power (default-to u0 (map-get? delegate-power user)))
  )
    (+ own-power delegated-power)
  )
)

(define-public (vote-with-delegation (proposal-id uint) (support bool))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    (effective-power (get-effective-voting-power tx-sender))
    (current-block stacks-block-height)
  )
    (asserts! (> effective-power u0) ERR_NOT_AUTHORIZED)
    (asserts! (<= current-block (get end-block proposal)) ERR_VOTING_ENDED)
    (asserts! (is-none (map-get? user-votes { proposal-id: proposal-id, voter: tx-sender })) ERR_ALREADY_VOTED)
    
    (map-set user-votes 
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: support, power: effective-power }
    )
    
    (if support
      (map-set proposals proposal-id 
        (merge proposal { votes-for: (+ (get votes-for proposal) effective-power) })
      )
      (map-set proposals proposal-id 
        (merge proposal { votes-against: (+ (get votes-against proposal) effective-power) })
      )
    )
    (ok true)
  )
)

(define-read-only (get-user-delegate (user principal))
  (map-get? user-delegates user)
)

(define-read-only (get-delegate-power (delegate principal))
  (default-to u0 (map-get? delegate-power delegate))
)

(define-read-only (get-effective-power (user principal))
  (get-effective-voting-power user)
)

(define-read-only (get-contract-owner-constant)
  CONTRACT_OWNER
)
