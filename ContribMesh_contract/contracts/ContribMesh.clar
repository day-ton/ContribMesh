;; ContribMesh
;; Quantifies DAO-member contributions across code commits, forum activity,
;; and working-group participation. Scores are stored on-chain and can drive
;; governance weight, reward distribution, or reputation badges.

;; ---------------------------------------------------------------------------
;; Constants
;; ---------------------------------------------------------------------------

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED          (err u100))
(define-constant ERR-ALREADY-REGISTERED      (err u101))
(define-constant ERR-NOT-REGISTERED          (err u102))
(define-constant ERR-INVALID-AMOUNT          (err u103))
(define-constant ERR-INVALID-CATEGORY        (err u104))
(define-constant ERR-ALREADY-RECORDER        (err u106))
(define-constant ERR-NOT-RECORDER            (err u107))
(define-constant ERR-WORKING-GROUP-NOT-FOUND (err u110))
(define-constant ERR-ALREADY-MEMBER          (err u111))
(define-constant ERR-NOT-MEMBER              (err u112))

;; Contribution category IDs
(define-constant CATEGORY-CODE-COMMIT    u1)
(define-constant CATEGORY-FORUM-POST     u2)
(define-constant CATEGORY-FORUM-REPLY    u3)
(define-constant CATEGORY-WORKING-GROUP  u4)
(define-constant CATEGORY-REVIEW         u5)
(define-constant CATEGORY-DOCUMENTATION  u6)

;; Base point values per contribution unit
(define-constant POINTS-CODE-COMMIT    u50)
(define-constant POINTS-FORUM-POST     u10)
(define-constant POINTS-FORUM-REPLY    u5)
(define-constant POINTS-WORKING-GROUP  u30)
(define-constant POINTS-REVIEW         u20)
(define-constant POINTS-DOCUMENTATION  u15)

;; Maximum units that can be recorded in a single call
(define-constant MAX-UNITS-PER-RECORD u100)

;; Decay factor: score * 9 / 10 each period = 10% decay
(define-constant DECAY-NUMERATOR   u9)
(define-constant DECAY-DENOMINATOR u10)

;; ---------------------------------------------------------------------------
;; Data vars
;; ---------------------------------------------------------------------------

(define-data-var current-period      uint stacks-block-height)
(define-data-var period-length       uint u1440)
(define-data-var period-start-block  uint stacks-block-height)
(define-data-var next-working-group-id uint u1)

;; ---------------------------------------------------------------------------
;; Data maps
;; ---------------------------------------------------------------------------

;; Registered DAO members
(define-map members
  { member: principal }
  {
    registered-at-block:  uint,
    registered-at-period: uint,
    active:               bool,
    display-name:         (string-ascii 64)
  }
)

;; Authorized contribution recorders (admins / oracles)
(define-map recorders
  { recorder: principal }
  { active: bool }
)

;; Per-member, per-period contribution tallies by category
(define-map contribution-tally
  { member: principal, period: uint, category: uint }
  { units: uint, points: uint }
)

;; Aggregate score per member per period
(define-map period-scores
  { member: principal, period: uint }
  { total-points: uint }
)

;; Lifetime cumulative score per member
(define-map lifetime-scores
  { member: principal }
  { total-points: uint, periods-active: uint }
)

;; Working groups
(define-map working-groups
  { group-id: uint }
  {
    name:               (string-ascii 64),
    description:        (string-ascii 256),
    created-at-period:  uint,
    active:             bool
  }
)

;; Working-group membership
(define-map working-group-members
  { group-id: uint, member: principal }
  {
    joined-at-period: uint,
    active:           bool
  }
)

;; ---------------------------------------------------------------------------
;; Private helpers
;; ---------------------------------------------------------------------------

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-recorder (addr principal))
  (match (map-get? recorders { recorder: addr })
    entry (get active entry)
    false
  )
)

(define-private (is-member (addr principal))
  (match (map-get? members { member: addr })
    entry (get active entry)
    false
  )
)

(define-private (category-base-points (category uint))
  (if (is-eq category CATEGORY-CODE-COMMIT)   POINTS-CODE-COMMIT
  (if (is-eq category CATEGORY-FORUM-POST)    POINTS-FORUM-POST
  (if (is-eq category CATEGORY-FORUM-REPLY)   POINTS-FORUM-REPLY
  (if (is-eq category CATEGORY-WORKING-GROUP) POINTS-WORKING-GROUP
  (if (is-eq category CATEGORY-REVIEW)        POINTS-REVIEW
  (if (is-eq category CATEGORY-DOCUMENTATION) POINTS-DOCUMENTATION
  u0))))))
)

(define-private (valid-category (category uint))
  (and (>= category u1) (<= category u6))
)

;; Add points to both the per-period aggregate and the lifetime total
(define-private (add-points-to-member (member principal) (period uint) (points uint))
  (let
    (
      (current-period-score
        (default-to { total-points: u0 }
          (map-get? period-scores { member: member, period: period })))
      (current-lifetime
        (default-to { total-points: u0, periods-active: u0 }
          (map-get? lifetime-scores { member: member })))
    )
    (map-set period-scores
      { member: member, period: period }
      { total-points: (+ (get total-points current-period-score) points) })
    (map-set lifetime-scores
      { member: member }
      {
        total-points:   (+ (get total-points current-lifetime) points),
        periods-active: (get periods-active current-lifetime)
      })
  )
)

;; ---------------------------------------------------------------------------
;; Period management
;; ---------------------------------------------------------------------------

;; Advance to the next period if enough blocks have elapsed.
;; Anyone can call this to keep the period counter current.
(define-public (try-advance-period)
  (let
    (
      (plen   (var-get period-length))
      (pstart (var-get period-start-block))
      (cur    (var-get current-period))
    )
    (if (>= stacks-block-height (+ pstart plen))
      (begin
        (var-set current-period (+ cur u1))
        (var-set period-start-block stacks-block-height)
        (ok (+ cur u1))
      )
      (ok cur)
    )
  )
)

;; Owner can set the period length in blocks
(define-public (set-period-length (blocks uint))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> blocks u0) ERR-INVALID-AMOUNT)
    (var-set period-length blocks)
    (ok blocks)
  )
)

;; ---------------------------------------------------------------------------
;; Recorder management (owner only)
;; ---------------------------------------------------------------------------

(define-public (add-recorder (recorder principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-recorder recorder)) ERR-ALREADY-RECORDER)
    (map-set recorders { recorder: recorder } { active: true })
    (ok recorder)
  )
)

(define-public (remove-recorder (recorder principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-recorder recorder) ERR-NOT-RECORDER)
    (map-set recorders { recorder: recorder } { active: false })
    (ok recorder)
  )
)

;; ---------------------------------------------------------------------------
;; Member registration
;; ---------------------------------------------------------------------------

(define-public (register-member (display-name (string-ascii 64)))
  (begin
    (asserts! (not (is-member tx-sender)) ERR-ALREADY-REGISTERED)
    (map-set members
      { member: tx-sender }
      {
        registered-at-block:  stacks-block-height,
        registered-at-period: (var-get current-period),
        active:               true,
        display-name:         display-name
      })
    (map-set lifetime-scores
      { member: tx-sender }
      { total-points: u0, periods-active: u0 })
    (ok tx-sender)
  )
)

;; Owner or the member themselves can deactivate a membership
(define-public (deactivate-member (member principal))
  (begin
    (asserts! (or (is-owner) (is-eq tx-sender member)) ERR-NOT-AUTHORIZED)
    (asserts! (is-member member) ERR-NOT-REGISTERED)
    (map-set members
      { member: member }
      (merge (unwrap-panic (map-get? members { member: member }))
             { active: false }))
    (ok member)
  )
)

;; Owner can reactivate a previously deactivated member
(define-public (reactivate-member (member principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts!
      (match (map-get? members { member: member })
        entry true
        false)
      ERR-NOT-REGISTERED)
    (map-set members
      { member: member }
      (merge (unwrap-panic (map-get? members { member: member }))
             { active: true }))
    (ok member)
  )
)

;; ---------------------------------------------------------------------------
;; Working-group management
;; ---------------------------------------------------------------------------

(define-public (create-working-group
    (name        (string-ascii 64))
    (description (string-ascii 256)))
  (let ((gid (var-get next-working-group-id)))
    (asserts! (or (is-owner) (is-recorder tx-sender)) ERR-NOT-AUTHORIZED)
    (map-set working-groups
      { group-id: gid }
      {
        name:              name,
        description:       description,
        created-at-period: (var-get current-period),
        active:            true
      })
    (var-set next-working-group-id (+ gid u1))
    (ok gid)
  )
)

(define-public (deactivate-working-group (group-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts!
      (match (map-get? working-groups { group-id: group-id })
        g (get active g)
        false)
      ERR-WORKING-GROUP-NOT-FOUND)
    (map-set working-groups
      { group-id: group-id }
      (merge (unwrap-panic (map-get? working-groups { group-id: group-id }))
             { active: false }))
    (ok group-id)
  )
)

(define-public (join-working-group (group-id uint))
  (begin
    (asserts! (is-member tx-sender) ERR-NOT-REGISTERED)
    (asserts!
      (match (map-get? working-groups { group-id: group-id })
        g (get active g)
        false)
      ERR-WORKING-GROUP-NOT-FOUND)
    (asserts!
      (is-none (map-get? working-group-members
        { group-id: group-id, member: tx-sender }))
      ERR-ALREADY-MEMBER)
    (map-set working-group-members
      { group-id: group-id, member: tx-sender }
      { joined-at-period: (var-get current-period), active: true })
    (ok group-id)
  )
)

(define-public (leave-working-group (group-id uint))
  (begin
    (asserts!
      (match (map-get? working-group-members
        { group-id: group-id, member: tx-sender })
        m (get active m)
        false)
      ERR-NOT-MEMBER)
    (map-set working-group-members
      { group-id: group-id, member: tx-sender }
      (merge
        (unwrap-panic (map-get? working-group-members
          { group-id: group-id, member: tx-sender }))
        { active: false }))
    (ok group-id)
  )
)

;; ---------------------------------------------------------------------------
;; Contribution recording
;; ---------------------------------------------------------------------------

;; Record a contribution for any registered member.
;; Only authorized recorders or the owner may call this.
;;
;; Parameters:
;;   member   - the contributing member
;;   category - one of CATEGORY-* constants (1-6)
;;   units    - number of contribution units (e.g. number of commits)
(define-public (record-contribution
    (member   principal)
    (category uint)
    (units    uint))
  (let
    (
      (period   (var-get current-period))
      (base-pts (category-base-points category))
      (points   (* base-pts units))
      (cur-tally
        (default-to { units: u0, points: u0 }
          (map-get? contribution-tally
            { member: member, period: period, category: category })))
    )
    (asserts! (or (is-owner) (is-recorder tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (is-member member) ERR-NOT-REGISTERED)
    (asserts! (valid-category category) ERR-INVALID-CATEGORY)
    (asserts! (and (> units u0) (<= units MAX-UNITS-PER-RECORD)) ERR-INVALID-AMOUNT)
    ;; Update tally for this category
    (map-set contribution-tally
      { member: member, period: period, category: category }
      {
        units:  (+ (get units cur-tally) units),
        points: (+ (get points cur-tally) points)
      })
    ;; Update aggregate scores
    (add-points-to-member member period points)
    (ok points)
  )
)

;; Convenience wrappers -------------------------------------------------------

(define-public (record-code-commit (member principal) (commits uint))
  (record-contribution member CATEGORY-CODE-COMMIT commits)
)

(define-public (record-forum-post (member principal) (posts uint))
  (record-contribution member CATEGORY-FORUM-POST posts)
)

(define-public (record-forum-reply (member principal) (replies uint))
  (record-contribution member CATEGORY-FORUM-REPLY replies)
)

;; Record attendance for a specific working group (validates membership first)
(define-public (record-working-group-participation
    (member   principal)
    (group-id uint)
    (sessions uint))
  (begin
    (asserts!
      (match (map-get? working-group-members
        { group-id: group-id, member: member })
        m (get active m)
        false)
      ERR-NOT-MEMBER)
    (record-contribution member CATEGORY-WORKING-GROUP sessions)
  )
)

(define-public (record-review (member principal) (reviews uint))
  (record-contribution member CATEGORY-REVIEW reviews)
)

(define-public (record-documentation (member principal) (docs uint))
  (record-contribution member CATEGORY-DOCUMENTATION docs)
)

;; ---------------------------------------------------------------------------
;; Score decay
;; ---------------------------------------------------------------------------

;; Apply a 10% decay to a member's lifetime score to reflect recency bias.
;; Should be called once per member at the start of each new period.
;; Owner or an authorized recorder may call this.
(define-public (apply-decay (member principal))
  (let
    (
      (ls
        (default-to { total-points: u0, periods-active: u0 }
          (map-get? lifetime-scores { member: member })))
      (decayed
        (/ (* (get total-points ls) DECAY-NUMERATOR) DECAY-DENOMINATOR))
    )
    (asserts! (or (is-owner) (is-recorder tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (is-member member) ERR-NOT-REGISTERED)
    (map-set lifetime-scores
      { member: member }
      {
        total-points:   decayed,
        periods-active: (+ (get periods-active ls) u1)
      })
    (ok decayed)
  )
)

;; ---------------------------------------------------------------------------
;; Read-only queries
;; ---------------------------------------------------------------------------

(define-read-only (get-current-period)
  (ok (var-get current-period))
)

(define-read-only (get-period-length)
  (ok (var-get period-length))
)

(define-read-only (get-member-info (member principal))
  (ok (map-get? members { member: member }))
)

(define-read-only (get-period-score (member principal) (period uint))
  (ok (default-to { total-points: u0 }
        (map-get? period-scores { member: member, period: period })))
)

(define-read-only (get-current-period-score (member principal))
  (ok (default-to { total-points: u0 }
        (map-get? period-scores
          { member: member, period: (var-get current-period) })))
)

(define-read-only (get-lifetime-score (member principal))
  (ok (default-to { total-points: u0, periods-active: u0 }
        (map-get? lifetime-scores { member: member })))
)

(define-read-only (get-category-tally
    (member   principal)
    (period   uint)
    (category uint))
  (ok (default-to { units: u0, points: u0 }
        (map-get? contribution-tally
          { member: member, period: period, category: category })))
)

(define-read-only (get-working-group (group-id uint))
  (ok (map-get? working-groups { group-id: group-id }))
)

(define-read-only (get-working-group-membership (group-id uint) (member principal))
  (ok (map-get? working-group-members { group-id: group-id, member: member }))
)

(define-read-only (is-active-recorder (addr principal))
  (ok (is-recorder addr))
)

(define-read-only (is-active-member (addr principal))
  (ok (is-member addr))
)

;; Number of blocks remaining until the current period ends
(define-read-only (blocks-until-next-period)
  (let
    (
      (pstart     (var-get period-start-block))
      (plen       (var-get period-length))
      (period-end (+ pstart plen))
    )
    (ok (if (>= stacks-block-height period-end)
          u0
          (- period-end stacks-block-height)))
  )
)

;; ---------------------------------------------------------------------------
;; Bootstrap: the deploying principal is a recorder by default
;; ---------------------------------------------------------------------------

(map-set recorders { recorder: CONTRACT-OWNER } { active: true })
