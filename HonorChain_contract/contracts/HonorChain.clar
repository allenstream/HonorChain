;; HonorChain - Academic Recognition Protocol
;; Reputation-weighted peer scoring and transparent award distribution

;; =============================================================================
;; Constants
;; =============================================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-ALREADY-REGISTERED   (err u101))
(define-constant ERR-NOT-REGISTERED       (err u102))
(define-constant ERR-INVALID-SCORE        (err u103))
(define-constant ERR-SELF-SCORE           (err u104))
(define-constant ERR-ALREADY-SCORED       (err u105))
(define-constant ERR-AWARD-NOT-FOUND      (err u106))
(define-constant ERR-AWARD-CLOSED         (err u107))
(define-constant ERR-ALREADY-NOMINATED    (err u108))
(define-constant ERR-NOT-NOMINATED        (err u109))
(define-constant ERR-INSUFFICIENT-REP     (err u110))
(define-constant ERR-AWARD-ACTIVE         (err u111))
(define-constant ERR-ZERO-AMOUNT          (err u112))
(define-constant ERR-TRANSFER-FAILED      (err u113))
(define-constant ERR-INVALID-DURATION     (err u114))
(define-constant ERR-NO-NOMINATIONS       (err u115))

;; Scoring bounds (1-100)
(define-constant MIN-SCORE u1)
(define-constant MAX-SCORE u100)

;; Minimum reputation required to nominate or vote in an award round
(define-constant MIN-REP-TO-NOMINATE u10)
(define-constant MIN-REP-TO-VOTE     u5)

;; Minimum blocks an award round must stay open (~1 day at 10-min blocks)
(define-constant MIN-ROUND-DURATION u144)

;; Protocol fee in basis points (2.5%)
(define-constant PROTOCOL-FEE-BPS u250)
(define-constant BPS-DIVISOR      u10000)

;; =============================================================================
;; Data Maps and Variables
;; =============================================================================

;; Global counters
(define-data-var next-award-id uint u1)
(define-data-var protocol-treasury uint u0)
(define-data-var total-scholars uint u0)

;; Scholar profiles
(define-map scholars
  { address: principal }
  {
    display-name:          (string-ascii 64),
    institution:           (string-ascii 128),
    field-of-study:        (string-ascii 64),
    reputation:            uint,
    total-scores-received: uint,
    cumulative-score:      uint,
    awards-won:            uint,
    registered-at:         uint,
    active:                bool
  }
)

;; Peer scoring ledger - each (scorer, subject) pair can only score once
(define-map peer-scores
  { scorer: principal, subject: principal }
  {
    score:      uint,
    comment:    (string-ascii 256),
    scored-at:  uint
  }
)

;; Award rounds
(define-map awards
  { award-id: uint }
  {
    title:            (string-ascii 128),
    description:      (string-ascii 512),
    creator:          principal,
    prize-pool:       uint,          ;; in microSTX
    closes-at:        uint,          ;; block height
    winner:           (optional principal),
    finalized:        bool,
    nomination-count: uint
  }
)

;; Nominations within an award round
(define-map nominations
  { award-id: uint, nominee: principal }
  {
    nominated-by:   principal,
    nominated-at:   uint,
    weighted-votes: uint,   ;; sum of voter reputation scores cast for this nominee
    vote-count:     uint
  }
)

;; Vote ledger - one vote per (award-id, voter)
(define-map votes
  { award-id: uint, voter: principal }
  {
    nominee:    principal,
    rep-weight: uint,
    voted-at:   uint
  }
)

;; Nominee index for iteration during finalization (up to 50 per award)
(define-map award-nominee-index
  { award-id: uint, index: uint }
  { nominee: principal }
)

;; =============================================================================
;; Private Helpers
;; =============================================================================

(define-private (is-registered (addr principal))
  (is-some (map-get? scholars { address: addr }))
)

(define-private (get-reputation (addr principal))
  (match (map-get? scholars { address: addr })
    scholar (get reputation scholar)
    u0
  )
)

(define-private (calculate-fee (amount uint))
  (/ (* amount PROTOCOL-FEE-BPS) BPS-DIVISOR)
)

;; Recalculate and store reputation as average peer score
(define-private (refresh-reputation (addr principal))
  (match (map-get? scholars { address: addr })
    scholar
      (let (
        (total-received (get total-scores-received scholar))
        (cumulative     (get cumulative-score scholar))
        (new-rep        (if (> total-received u0)
                           (/ cumulative total-received)
                           u0))
      )
        (map-set scholars
          { address: addr }
          (merge scholar { reputation: new-rep })
        )
      )
    false
  )
)

;; Fold iterator: track the nominee with the highest weighted-vote tally
(define-private (find-winner-iter
    (index uint)
    (state { award-id: uint, best-nominee: (optional principal), best-votes: uint })
  )
  (let (
    (award-id (get award-id state))
    (entry    (map-get? award-nominee-index { award-id: award-id, index: index }))
  )
    (match entry
      nominee-entry
        (let (
          (nominee  (get nominee nominee-entry))
          (nom-data (map-get? nominations { award-id: award-id, nominee: nominee }))
        )
          (match nom-data
            n
              (if (> (get weighted-votes n) (get best-votes state))
                (merge state {
                  best-nominee: (some nominee),
                  best-votes:   (get weighted-votes n)
                })
                state
              )
            state
          )
        )
      state
    )
  )
)

;; =============================================================================
;; Scholar Registration
;; =============================================================================

(define-public (register-scholar
    (display-name   (string-ascii 64))
    (institution    (string-ascii 128))
    (field-of-study (string-ascii 64))
  )
  (begin
    (asserts! (not (is-registered tx-sender)) ERR-ALREADY-REGISTERED)
    (map-set scholars
      { address: tx-sender }
      {
        display-name:          display-name,
        institution:           institution,
        field-of-study:        field-of-study,
        reputation:            u0,
        total-scores-received: u0,
        cumulative-score:      u0,
        awards-won:            u0,
        registered-at:         stacks-block-height,
        active:                true
      }
    )
    (var-set total-scholars (+ (var-get total-scholars) u1))
    (ok true)
  )
)

(define-public (update-scholar-profile
    (display-name   (string-ascii 64))
    (institution    (string-ascii 128))
    (field-of-study (string-ascii 64))
  )
  (let ((scholar (unwrap! (map-get? scholars { address: tx-sender }) ERR-NOT-REGISTERED)))
    (map-set scholars
      { address: tx-sender }
      (merge scholar {
        display-name:   display-name,
        institution:    institution,
        field-of-study: field-of-study
      })
    )
    (ok true)
  )
)

;; =============================================================================
;; Peer Scoring
;; =============================================================================

;; Score a peer scholar (1-100). Each (scorer, subject) pair is unique forever.
(define-public (score-peer
    (subject principal)
    (score   uint)
    (comment (string-ascii 256))
  )
  (begin
    (asserts! (is-registered tx-sender)  ERR-NOT-REGISTERED)
    (asserts! (is-registered subject)    ERR-NOT-REGISTERED)
    (asserts! (not (is-eq tx-sender subject)) ERR-SELF-SCORE)
    (asserts! (and (>= score MIN-SCORE) (<= score MAX-SCORE)) ERR-INVALID-SCORE)
    (asserts! (is-none (map-get? peer-scores { scorer: tx-sender, subject: subject }))
              ERR-ALREADY-SCORED)

    (map-set peer-scores
      { scorer: tx-sender, subject: subject }
      { score: score, comment: comment, scored-at: stacks-block-height }
    )

    (let ((subject-data (unwrap! (map-get? scholars { address: subject }) ERR-NOT-REGISTERED)))
      (map-set scholars
        { address: subject }
        (merge subject-data {
          total-scores-received: (+ (get total-scores-received subject-data) u1),
          cumulative-score:      (+ (get cumulative-score subject-data) score)
        })
      )
    )
    (refresh-reputation subject)
    (ok true)
  )
)

;; =============================================================================
;; Award Management
;; =============================================================================

;; Create a new award round; caller funds the prize pool in microSTX
(define-public (create-award
    (title       (string-ascii 128))
    (description (string-ascii 512))
    (prize-pool  uint)
    (duration    uint)   ;; duration in blocks
  )
  (begin
    (asserts! (is-registered tx-sender)         ERR-NOT-REGISTERED)
    (asserts! (> prize-pool u0)                  ERR-ZERO-AMOUNT)
    (asserts! (>= duration MIN-ROUND-DURATION)   ERR-INVALID-DURATION)

    (let (
      (award-id  (var-get next-award-id))
      (closes-at (+ stacks-block-height duration))
    )
      (unwrap! (stx-transfer? prize-pool tx-sender (as-contract tx-sender))
               ERR-TRANSFER-FAILED)

      (map-set awards
        { award-id: award-id }
        {
          title:            title,
          description:      description,
          creator:          tx-sender,
          prize-pool:       prize-pool,
          closes-at:        closes-at,
          winner:           none,
          finalized:        false,
          nomination-count: u0
        }
      )
      (var-set next-award-id (+ award-id u1))
      (ok award-id)
    )
  )
)

;; Nominate a registered scholar for an active award
;; Nominator must hold at least MIN-REP-TO-NOMINATE reputation
(define-public (nominate-scholar
    (award-id uint)
    (nominee  principal)
  )
  (let (
    (award         (unwrap! (map-get? awards { award-id: award-id }) ERR-AWARD-NOT-FOUND))
    (nominator-rep (get-reputation tx-sender))
  )
    (asserts! (is-registered tx-sender)  ERR-NOT-REGISTERED)
    (asserts! (is-registered nominee)    ERR-NOT-REGISTERED)
    (asserts! (not (get finalized award)) ERR-AWARD-CLOSED)
    (asserts! (< stacks-block-height (get closes-at award)) ERR-AWARD-CLOSED)
    (asserts! (>= nominator-rep MIN-REP-TO-NOMINATE) ERR-INSUFFICIENT-REP)
    (asserts! (is-none (map-get? nominations { award-id: award-id, nominee: nominee }))
              ERR-ALREADY-NOMINATED)

    (let ((nom-index (get nomination-count award)))
      (map-set nominations
        { award-id: award-id, nominee: nominee }
        {
          nominated-by:   tx-sender,
          nominated-at:   stacks-block-height,
          weighted-votes: u0,
          vote-count:     u0
        }
      )
      (map-set award-nominee-index
        { award-id: award-id, index: nom-index }
        { nominee: nominee }
      )
      (map-set awards
        { award-id: award-id }
        (merge award { nomination-count: (+ nom-index u1) })
      )
      (ok true)
    )
  )
)

;; Cast a reputation-weighted vote for a nominated scholar
;; Each registered scholar may vote once per award round
(define-public (vote-for-nominee
    (award-id uint)
    (nominee  principal)
  )
  (let (
    (award     (unwrap! (map-get? awards { award-id: award-id }) ERR-AWARD-NOT-FOUND))
    (voter-rep (get-reputation tx-sender))
  )
    (asserts! (is-registered tx-sender)  ERR-NOT-REGISTERED)
    (asserts! (not (get finalized award)) ERR-AWARD-CLOSED)
    (asserts! (< stacks-block-height (get closes-at award)) ERR-AWARD-CLOSED)
    (asserts! (>= voter-rep MIN-REP-TO-VOTE) ERR-INSUFFICIENT-REP)
    (asserts! (is-none (map-get? votes { award-id: award-id, voter: tx-sender }))
              ERR-ALREADY-SCORED)
    (asserts! (is-some (map-get? nominations { award-id: award-id, nominee: nominee }))
              ERR-NOT-NOMINATED)

    (map-set votes
      { award-id: award-id, voter: tx-sender }
      { nominee: nominee, rep-weight: voter-rep, voted-at: stacks-block-height }
    )

    (let ((nom (unwrap! (map-get? nominations { award-id: award-id, nominee: nominee })
                        ERR-NOT-NOMINATED)))
      (map-set nominations
        { award-id: award-id, nominee: nominee }
        (merge nom {
          weighted-votes: (+ (get weighted-votes nom) voter-rep),
          vote-count:     (+ (get vote-count nom) u1)
        })
      )
    )
    (ok true)
  )
)

;; Finalize an award after the voting window has closed.
;; Identifies the winner by highest cumulative reputation-weighted votes,
;; deducts the protocol fee, and transfers the net prize to the winner.
(define-public (finalize-award (award-id uint))
  (let (
    (award (unwrap! (map-get? awards { award-id: award-id }) ERR-AWARD-NOT-FOUND))
  )
    (asserts! (not (get finalized award)) ERR-AWARD-CLOSED)
    (asserts! (>= stacks-block-height (get closes-at award)) ERR-AWARD-ACTIVE)
    (asserts! (> (get nomination-count award) u0) ERR-NO-NOMINATIONS)

    ;; Supports up to 50 nominees per round via fold over static index list
    (let (
      (indices     (list u0 u1 u2 u3 u4 u5 u6 u7 u8 u9
                         u10 u11 u12 u13 u14 u15 u16 u17 u18 u19
                         u20 u21 u22 u23 u24 u25 u26 u27 u28 u29
                         u30 u31 u32 u33 u34 u35 u36 u37 u38 u39
                         u40 u41 u42 u43 u44 u45 u46 u47 u48 u49))
      (init-state  { award-id: award-id, best-nominee: none, best-votes: u0 })
      (final-state (fold find-winner-iter indices init-state))
      (winner      (unwrap! (get best-nominee final-state) ERR-NO-NOMINATIONS))
      (prize-pool  (get prize-pool award))
      (fee         (calculate-fee prize-pool))
      (payout      (- prize-pool fee))
    )
      ;; Accumulate protocol fee on-chain
      (var-set protocol-treasury (+ (var-get protocol-treasury) fee))

      ;; Transfer net prize to winner
      (unwrap! (as-contract (stx-transfer? payout tx-sender winner))
               ERR-TRANSFER-FAILED)

      ;; Record outcome
      (map-set awards
        { award-id: award-id }
        (merge award { finalized: true, winner: (some winner) })
      )

      ;; Increment winner's award tally
      (match (map-get? scholars { address: winner })
        w (map-set scholars
            { address: winner }
            (merge w { awards-won: (+ (get awards-won w) u1) })
          )
        false
      )

      (ok winner)
    )
  )
)

;; Contract owner withdraws accumulated protocol fees to a recipient address
(define-public (withdraw-protocol-fees (recipient principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (let ((amount (var-get protocol-treasury)))
      (asserts! (> amount u0) ERR-ZERO-AMOUNT)
      (var-set protocol-treasury u0)
      (unwrap! (as-contract (stx-transfer? amount tx-sender recipient))
               ERR-TRANSFER-FAILED)
      (ok amount)
    )
  )
)

;; =============================================================================
;; Read-Only Functions
;; =============================================================================

(define-read-only (get-scholar (addr principal))
  (map-get? scholars { address: addr })
)

(define-read-only (get-peer-score (scorer principal) (subject principal))
  (map-get? peer-scores { scorer: scorer, subject: subject })
)

(define-read-only (get-award (award-id uint))
  (map-get? awards { award-id: award-id })
)

(define-read-only (get-nomination (award-id uint) (nominee principal))
  (map-get? nominations { award-id: award-id, nominee: nominee })
)

(define-read-only (get-vote (award-id uint) (voter principal))
  (map-get? votes { award-id: award-id, voter: voter })
)

(define-read-only (get-nominee-at-index (award-id uint) (index uint))
  (map-get? award-nominee-index { award-id: award-id, index: index })
)

(define-read-only (get-scholar-reputation (addr principal))
  (get-reputation addr)
)

(define-read-only (is-award-active (award-id uint))
  (match (map-get? awards { award-id: award-id })
    award (and
             (not (get finalized award))
             (< stacks-block-height (get closes-at award))
           )
    false
  )
)

(define-read-only (get-effective-payout (prize-pool uint))
  (let ((fee (calculate-fee prize-pool)))
    {
      gross:   prize-pool,
      fee:     fee,
      net:     (- prize-pool fee),
      fee-bps: PROTOCOL-FEE-BPS
    }
  )
)

(define-read-only (get-protocol-stats)
  {
    total-scholars:    (var-get total-scholars),
    next-award-id:     (var-get next-award-id),
    protocol-treasury: (var-get protocol-treasury),
    current-block:     stacks-block-height
  }
)
