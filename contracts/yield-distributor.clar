(define-constant ERR_NOT_AUTHORIZED (err u400))
(define-constant ERR_NO_CLAIMABLE_YIELD (err u401))
(define-constant ERR_DISTRIBUTION_TOO_SOON (err u402))
(define-constant ERR_INVALID_YIELD_RATE (err u403))

(define-constant BLOCKS_PER_DISTRIBUTION u1440)
(define-constant DEFAULT_YIELD_RATE u200)
(define-constant YIELD_PRECISION u10000)

(define-data-var contract-owner principal tx-sender)
(define-data-var current-epoch uint u0)
(define-data-var last-distribution-block uint u0)
(define-data-var yield-rate uint DEFAULT_YIELD_RATE)
(define-data-var total-distributed uint u0)

(define-map user-stakes
  { user: principal, epoch: uint }
  { stake-amount: uint, btc-amount: uint, entry-block: uint }
)

(define-map user-claimed
  principal
  { total-claimed: uint, last-claim-epoch: uint }
)

(define-map epoch-snapshots
  uint
  { total-stx: uint, total-btc: uint, snapshot-block: uint }
)

(define-public (record-stake-snapshot)
  (let (
    (current-total-stx (contract-call? .DAO-Controlled-Investment-Pool get-total-staked-stx))
    (current-total-btc (contract-call? .DAO-Controlled-Investment-Pool get-total-staked-btc))
    (new-epoch (+ (var-get current-epoch) u1))
  )
    (asserts! (>= (- stacks-block-height (var-get last-distribution-block)) BLOCKS_PER_DISTRIBUTION) ERR_DISTRIBUTION_TOO_SOON)
    (map-set epoch-snapshots new-epoch {
      total-stx: current-total-stx,
      total-btc: current-total-btc,
      snapshot-block: stacks-block-height
    })
    (var-set current-epoch new-epoch)
    (var-set last-distribution-block stacks-block-height)
    (ok new-epoch)
  )
)

(define-private (calculate-user-yield (user principal) (epoch uint))
  (let (
    (user-stx (contract-call? .DAO-Controlled-Investment-Pool get-user-stx-balance user))
    (user-btc (contract-call? .DAO-Controlled-Investment-Pool get-user-btc-balance user))
    (user-weight (+ user-stx (* user-btc u2)))
    (snapshot (unwrap! (map-get? epoch-snapshots epoch) u0))
    (total-weight (+ (get total-stx snapshot) (* (get total-btc snapshot) u2)))
  )
    (if (is-eq total-weight u0)
      u0
      (/ (* user-weight (var-get yield-rate) total-weight) (* YIELD_PRECISION total-weight))
    )
  )
)

(define-public (claim-yield)
  (let (
    (user-claim-data (default-to { total-claimed: u0, last-claim-epoch: u0 } (map-get? user-claimed tx-sender)))
    (last-claimed-epoch (get last-claim-epoch user-claim-data))
    (current-epoch-val (var-get current-epoch))
    (claimable-amount (calculate-user-yield tx-sender current-epoch-val))
  )
    (asserts! (> current-epoch-val last-claimed-epoch) ERR_NO_CLAIMABLE_YIELD)
    (asserts! (> claimable-amount u0) ERR_NO_CLAIMABLE_YIELD)
    (map-set user-claimed tx-sender {
      total-claimed: (+ (get total-claimed user-claim-data) claimable-amount),
      last-claim-epoch: current-epoch-val
    })
    (var-set total-distributed (+ (var-get total-distributed) claimable-amount))
    (ok claimable-amount)
  )
)

(define-public (set-yield-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
    (asserts! (<= new-rate u1000) ERR_INVALID_YIELD_RATE)
    (var-set yield-rate new-rate)
    (ok new-rate)
  )
)

(define-read-only (get-claimable-yield (user principal))
  (let (
    (user-claim-data (default-to { total-claimed: u0, last-claim-epoch: u0 } (map-get? user-claimed user)))
    (last-claimed-epoch (get last-claim-epoch user-claim-data))
    (current-epoch-val (var-get current-epoch))
  )
    (if (> current-epoch-val last-claimed-epoch)
      (ok (calculate-user-yield user current-epoch-val))
      (ok u0)
    )
  )
)

(define-read-only (get-current-epoch)
  (var-get current-epoch)
)

(define-read-only (get-yield-rate)
  (var-get yield-rate)
)

(define-read-only (get-total-distributed)
  (var-get total-distributed)
)

(define-read-only (get-user-claim-data (user principal))
  (map-get? user-claimed user)
)
