(define-constant ERR_REPUTATION_NOT_FOUND (err u200))
(define-constant REPUTATION_PRECISION u10000)
(define-constant MAX_REPUTATION_SCORE u10000)

(define-map user-reputation
  principal
  {
    proposals-created: uint,
    proposals-passed: uint,
    votes-cast: uint,
    correct-votes: uint,
    reputation-score: uint,
    last-updated: uint
  }
)

(define-map proposal-outcomes
  uint
  {
    creator: principal,
    passed: bool,
    finalized: bool
  }
)

(define-private (calculate-reputation-score (proposals-created uint) (proposals-passed uint) (votes-cast uint) (correct-votes uint))
  (if (and (is-eq proposals-created u0) (is-eq votes-cast u0))
    u5000
    (let (
      (proposal-success-rate (if (> proposals-created u0)
        (/ (* proposals-passed REPUTATION_PRECISION) proposals-created)
        u5000))
      (voting-accuracy (if (> votes-cast u0)
        (/ (* correct-votes REPUTATION_PRECISION) votes-cast)
        u5000))
      (weighted-score (/ (+ (* proposal-success-rate u6) (* voting-accuracy u4)) u10))
    )
      (if (> weighted-score MAX_REPUTATION_SCORE) MAX_REPUTATION_SCORE weighted-score)
    )
  )
)

(define-public (update-proposal-reputation (proposal-id uint) (creator principal) (passed bool))
  (let (
    (current-rep (default-to 
      { proposals-created: u0, proposals-passed: u0, votes-cast: u0, correct-votes: u0, reputation-score: u5000, last-updated: u0 }
      (map-get? user-reputation creator)))
    (new-proposals-created (+ (get proposals-created current-rep) u1))
    (new-proposals-passed (if passed (+ (get proposals-passed current-rep) u1) (get proposals-passed current-rep)))
    (new-score (calculate-reputation-score new-proposals-created new-proposals-passed (get votes-cast current-rep) (get correct-votes current-rep)))
  )
    (map-set user-reputation creator {
      proposals-created: new-proposals-created,
      proposals-passed: new-proposals-passed,
      votes-cast: (get votes-cast current-rep),
      correct-votes: (get correct-votes current-rep),
      reputation-score: new-score,
      last-updated: stacks-block-height
    })
    (map-set proposal-outcomes proposal-id { creator: creator, passed: passed, finalized: true })
    (ok new-score)
  )
)

(define-public (update-voter-reputation (voter principal) (proposal-id uint) (vote-was-correct bool))
  (let (
    (current-rep (default-to 
      { proposals-created: u0, proposals-passed: u0, votes-cast: u0, correct-votes: u0, reputation-score: u5000, last-updated: u0 }
      (map-get? user-reputation voter)))
    (new-votes-cast (+ (get votes-cast current-rep) u1))
    (new-correct-votes (if vote-was-correct (+ (get correct-votes current-rep) u1) (get correct-votes current-rep)))
    (new-score (calculate-reputation-score (get proposals-created current-rep) (get proposals-passed current-rep) new-votes-cast new-correct-votes))
  )
    (map-set user-reputation voter {
      proposals-created: (get proposals-created current-rep),
      proposals-passed: (get proposals-passed current-rep),
      votes-cast: new-votes-cast,
      correct-votes: new-correct-votes,
      reputation-score: new-score,
      last-updated: stacks-block-height
    })
    (ok new-score)
  )
)

(define-read-only (get-user-reputation (user principal))
  (map-get? user-reputation user)
)

(define-read-only (get-reputation-score (user principal))
  (match (map-get? user-reputation user)
    rep (get reputation-score rep)
    u5000
  )
)

(define-read-only (get-proposal-success-rate (user principal))
  (match (map-get? user-reputation user)
    rep (if (> (get proposals-created rep) u0)
      (/ (* (get proposals-passed rep) u100) (get proposals-created rep))
      u0)
    u0
  )
)

(define-read-only (get-voting-accuracy (user principal))
  (match (map-get? user-reputation user)
    rep (if (> (get votes-cast rep) u0)
      (/ (* (get correct-votes rep) u100) (get votes-cast rep))
      u0)
    u0
  )
)