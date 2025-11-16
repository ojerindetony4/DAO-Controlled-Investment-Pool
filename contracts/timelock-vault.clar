(define-constant ERR_NOT_AUTHORIZED (err u500))
(define-constant ERR_INVALID_LOCK_PERIOD (err u501))
(define-constant ERR_LOCK_NOT_FOUND (err u502))
(define-constant ERR_LOCK_ACTIVE (err u503))
(define-constant ERR_INSUFFICIENT_STAKE (err u504))

(define-constant LOCK_PERIOD_30_DAYS u4320)
(define-constant LOCK_PERIOD_90_DAYS u12960)
(define-constant LOCK_PERIOD_180_DAYS u25920)

(define-data-var vault-counter uint u0)
(define-data-var total-locked-value uint u0)

(define-map user-locks
  { user: principal, lock-id: uint }
  {
    stx-amount: uint,
    btc-amount: uint,
    lock-period: uint,
    start-block: uint,
    end-block: uint,
    voting-multiplier: uint,
    yield-multiplier: uint,
    withdrawn: bool
  }
)

(define-map user-lock-count principal uint)

(define-private (calculate-multipliers (lock-period uint))
  (if (is-eq lock-period LOCK_PERIOD_180_DAYS)
    { voting-multiplier: u300, yield-multiplier: u200 }
    (if (is-eq lock-period LOCK_PERIOD_90_DAYS)
      { voting-multiplier: u200, yield-multiplier: u150 }
      { voting-multiplier: u150, yield-multiplier: u120 }
    )
  )
)

(define-public (create-lock (stx-amount uint) (btc-amount uint) (lock-period uint))
  (let (
    (user-stx-balance (contract-call? .DAO-Controlled-Investment-Pool get-user-stx-balance tx-sender))
    (user-btc-balance (contract-call? .DAO-Controlled-Investment-Pool get-user-btc-balance tx-sender))
    (multipliers (calculate-multipliers lock-period))
    (lock-count (default-to u0 (map-get? user-lock-count tx-sender)))
    (lock-id (+ lock-count u1))
  )
    (asserts! (or (is-eq lock-period LOCK_PERIOD_30_DAYS) (is-eq lock-period LOCK_PERIOD_90_DAYS) (is-eq lock-period LOCK_PERIOD_180_DAYS)) ERR_INVALID_LOCK_PERIOD)
    (asserts! (>= user-stx-balance stx-amount) ERR_INSUFFICIENT_STAKE)
    (asserts! (>= user-btc-balance btc-amount) ERR_INSUFFICIENT_STAKE)
    (map-set user-locks { user: tx-sender, lock-id: lock-id } {
      stx-amount: stx-amount,
      btc-amount: btc-amount,
      lock-period: lock-period,
      start-block: stacks-block-height,
      end-block: (+ stacks-block-height lock-period),
      voting-multiplier: (get voting-multiplier multipliers),
      yield-multiplier: (get yield-multiplier multipliers),
      withdrawn: false
    })
    (map-set user-lock-count tx-sender lock-id)
    (var-set total-locked-value (+ (var-get total-locked-value) (+ stx-amount (* btc-amount u2))))
    (ok lock-id)
  )
)

(define-public (withdraw-lock (lock-id uint))
  (let ((lock-data (unwrap! (map-get? user-locks { user: tx-sender, lock-id: lock-id }) ERR_LOCK_NOT_FOUND)))
    (asserts! (>= stacks-block-height (get end-block lock-data)) ERR_LOCK_ACTIVE)
    (asserts! (not (get withdrawn lock-data)) ERR_NOT_AUTHORIZED)
    (map-set user-locks { user: tx-sender, lock-id: lock-id } (merge lock-data { withdrawn: true }))
    (var-set total-locked-value (- (var-get total-locked-value) (+ (get stx-amount lock-data) (* (get btc-amount lock-data) u2))))
    (ok true)
  )
)

(define-read-only (get-lock-data (user principal) (lock-id uint))
  (map-get? user-locks { user: user, lock-id: lock-id })
)

(define-read-only (get-total-locked-value)
  (var-get total-locked-value)
)

(define-read-only (get-user-lock-count (user principal))
  (default-to u0 (map-get? user-lock-count user))
)
