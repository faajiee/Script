;; Script.clar
;; Screenplay ownership and adaptation rights management.
;; Handles draft versions, co-authorship splits, and option agreements on-chain.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-SCRIPT-NOT-FOUND      (err u101))
(define-constant ERR-DRAFT-NOT-FOUND       (err u102))
(define-constant ERR-OPTION-NOT-FOUND      (err u103))
(define-constant ERR-ALREADY-EXISTS        (err u104))
(define-constant ERR-INVALID-SHARE         (err u105))
(define-constant ERR-SHARES-EXCEED-MAX     (err u106))
(define-constant ERR-OPTION-EXPIRED        (err u107))
(define-constant ERR-OPTION-NOT-ACTIVE     (err u108))
(define-constant ERR-OPTION-ALREADY-ACTIVE (err u109))
(define-constant ERR-SCRIPT-OPTIONED       (err u110))
(define-constant ERR-INVALID-PERIOD        (err u111))
(define-constant ERR-INVALID-PRICE         (err u112))
(define-constant ERR-INSUFFICIENT-FUNDS    (err u113))
(define-constant ERR-TRANSFER-FAILED       (err u114))
(define-constant ERR-INVALID-TITLE         (err u115))
(define-constant ERR-CO-AUTHOR-NOT-FOUND   (err u116))
(define-constant ERR-SELF-CO-AUTHOR        (err u117))
(define-constant ERR-SCRIPT-SOLD           (err u118))
(define-constant ERR-DRAFT-LIMIT-REACHED   (err u119))

;; Script status values
(define-constant STATUS-ACTIVE      u1)
(define-constant STATUS-OPTIONED    u2)
(define-constant STATUS-SOLD        u3)
(define-constant STATUS-ARCHIVED    u4)

;; Option status values
(define-constant OPTION-ACTIVE    u1)
(define-constant OPTION-EXERCISED u2)
(define-constant OPTION-EXPIRED   u3)
(define-constant OPTION-CANCELLED u4)

;; Adaptation type values
(define-constant ADAPT-FEATURE-FILM   u1)
(define-constant ADAPT-TV-SERIES      u2)
(define-constant ADAPT-SHORT-FILM     u3)
(define-constant ADAPT-DOCUMENTARY    u4)
(define-constant ADAPT-STAGE          u5)
(define-constant ADAPT-DIGITAL        u6)

;; Shares are in basis points (out of 10000 = 100%)
(define-constant MAX-SHARES u10000)

;; Maximum drafts per script
(define-constant MAX-DRAFTS u100)

;; Minimum option period in blocks (~1 day at ~10 min/block)
(define-constant MIN-OPTION-BLOCKS u144)

;; ============================================================
;; DATA MAPS AND VARS
;; ============================================================

;; Global counters
(define-data-var next-script-id uint u1)
(define-data-var next-option-id uint u1)

;; Core script record
(define-map scripts
  { script-id: uint }
  {
    title:                  (string-ascii 200),
    logline:                (string-ascii 500),
    genre:                  (string-ascii 50),
    primary-author:         principal,
    registered-at:          uint,             ;; stacks-block-height at registration
    current-draft:          uint,             ;; latest draft number
    status:                 uint,             ;; STATUS-* constant
    total-shares-allocated: uint              ;; basis points allocated to co-authors
  }
)

;; Draft versions indexed by (script-id, draft-number)
(define-map drafts
  { script-id: uint, draft-number: uint }
  {
    ipfs-hash:    (string-ascii 100),  ;; IPFS CID of the draft document
    submitted-by: principal,
    submitted-at: uint,
    notes:        (string-ascii 300)
  }
)

;; Co-authorship records: each entry is (script-id, co-author) -> share in basis points.
;; Primary author's share = MAX-SHARES - total-shares-allocated.
(define-map co-authorships
  { script-id: uint, author: principal }
  {
    share-bps: uint,   ;; basis points (e.g. 3000 = 30%)
    added-at:  uint,
    added-by:  principal
  }
)

;; Option agreements
(define-map options
  { option-id: uint }
  {
    script-id:       uint,
    optionee:        principal,    ;; party holding the option
    option-price:    uint,         ;; micro-STX paid to secure the option
    exercise-price:  uint,         ;; micro-STX to fully acquire rights
    period-blocks:   uint,         ;; duration of option in blocks
    start-block:     uint,         ;; stacks-block-height when option was granted
    end-block:       uint,         ;; start-block + period-blocks
    adaptation-type: uint,         ;; ADAPT-* constant
    status:          uint,         ;; OPTION-* constant
    exercised-at:    uint          ;; block when exercised (0 if not yet exercised)
  }
)

;; Reverse lookup: script-id -> currently active option-id
(define-map script-active-option
  { script-id: uint }
  { option-id: uint }
)

;; Total number of options ever created for a script
(define-map script-option-count
  { script-id: uint }
  { count: uint }
)

;; Total number of scripts each principal is associated with
(define-map author-script-count
  { author: principal }
  { count: uint }
)

;; Pending proceeds pool: co-author shares collected from option fees / exercise payments.
;; Keyed by (script-id, primary-author) since the primary author holds the pool.
(define-map pending-proceeds
  { script-id: uint, recipient: principal }
  { amount: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-primary-author (script-id uint) (caller principal))
  (match (map-get? scripts { script-id: script-id })
    script (is-eq (get primary-author script) caller)
    false
  )
)

(define-private (is-co-author (script-id uint) (caller principal))
  (is-some (map-get? co-authorships { script-id: script-id, author: caller }))
)

(define-private (is-any-author (script-id uint) (caller principal))
  (or
    (is-primary-author script-id caller)
    (is-co-author script-id caller)
  )
)

(define-private (get-script-status (script-id uint))
  (match (map-get? scripts { script-id: script-id })
    script (get status script)
    u0
  )
)

;; A script is editable when ACTIVE or OPTIONED (not sold or archived).
(define-private (script-is-editable (script-id uint))
  (let ((status (get-script-status script-id)))
    (or (is-eq status STATUS-ACTIVE) (is-eq status STATUS-OPTIONED))
  )
)

(define-private (increment-author-script-count (author principal))
  (let ((current (default-to { count: u0 } (map-get? author-script-count { author: author }))))
    (map-set author-script-count { author: author } { count: (+ (get count current) u1) })
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS
;; ============================================================

;; ------------------------------------
;; Script Registration
;; ------------------------------------

;; Register a new screenplay and record draft #1.
;;
;; title        - display name (1-200 chars)
;; logline      - one-sentence summary (max 500 chars)
;; genre        - genre tag e.g. "thriller" (max 50 chars)
;; ipfs-hash    - IPFS CID of the initial draft document
;; draft-notes  - notes for draft #1
;;
;; Returns: (ok script-id) on success.
(define-public (register-script
  (title       (string-ascii 200))
  (logline     (string-ascii 500))
  (genre       (string-ascii 50))
  (ipfs-hash   (string-ascii 100))
  (draft-notes (string-ascii 300))
)
  (let (
    (script-id (var-get next-script-id))
    (caller    tx-sender)
    (now       stacks-block-height)
  )
    (asserts! (> (len title) u0) ERR-INVALID-TITLE)
    (map-set scripts { script-id: script-id }
      {
        title:                  title,
        logline:                logline,
        genre:                  genre,
        primary-author:         caller,
        registered-at:          now,
        current-draft:          u1,
        status:                 STATUS-ACTIVE,
        total-shares-allocated: u0
      }
    )
    (map-set drafts { script-id: script-id, draft-number: u1 }
      {
        ipfs-hash:    ipfs-hash,
        submitted-by: caller,
        submitted-at: now,
        notes:        draft-notes
      }
    )
    (map-set script-option-count { script-id: script-id } { count: u0 })
    (increment-author-script-count caller)
    (var-set next-script-id (+ script-id u1))
    (ok script-id)
  )
)

;; ------------------------------------
;; Draft Management
;; ------------------------------------

;; Submit a new draft version for an existing script.
;; Only the primary author or any co-author may submit.
;; Returns: (ok new-draft-number) on success.
(define-public (submit-draft
  (script-id   uint)
  (ipfs-hash   (string-ascii 100))
  (draft-notes (string-ascii 300))
)
  (let (
    (caller tx-sender)
    (now    stacks-block-height)
  )
    (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
      (asserts! (is-any-author script-id caller)    ERR-NOT-AUTHORIZED)
      (asserts! (script-is-editable script-id)      ERR-SCRIPT-SOLD)
      (let ((next-draft (+ (get current-draft script) u1)))
        (asserts! (<= next-draft MAX-DRAFTS) ERR-DRAFT-LIMIT-REACHED)
        (map-set drafts { script-id: script-id, draft-number: next-draft }
          {
            ipfs-hash:    ipfs-hash,
            submitted-by: caller,
            submitted-at: now,
            notes:        draft-notes
          }
        )
        (map-set scripts { script-id: script-id }
          (merge script { current-draft: next-draft })
        )
        (ok next-draft)
      )
    )
  )
)

;; ------------------------------------
;; Co-Authorship
;; ------------------------------------

;; Add a co-author and assign them a share in basis points.
;; Only the primary author may add co-authors.
;; Total co-author shares must remain below 10000 bps (primary retains >= 1 bp).
;; Returns: (ok true) on success.
(define-public (add-co-author
  (script-id uint)
  (co-author  principal)
  (share-bps  uint)
)
  (let (
    (caller tx-sender)
    (now    stacks-block-height)
  )
    (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
      (asserts! (is-primary-author script-id caller) ERR-NOT-AUTHORIZED)
      (asserts! (not (is-eq co-author caller))       ERR-SELF-CO-AUTHOR)
      (asserts! (script-is-editable script-id)       ERR-SCRIPT-SOLD)
      (asserts! (> share-bps u0)                     ERR-INVALID-SHARE)
      (asserts! (< share-bps MAX-SHARES)             ERR-INVALID-SHARE)
      (asserts!
        (is-none (map-get? co-authorships { script-id: script-id, author: co-author }))
        ERR-ALREADY-EXISTS
      )
      (let ((new-total (+ (get total-shares-allocated script) share-bps)))
        (asserts! (< new-total MAX-SHARES) ERR-SHARES-EXCEED-MAX)
        (map-set co-authorships { script-id: script-id, author: co-author }
          {
            share-bps: share-bps,
            added-at:  now,
            added-by:  caller
          }
        )
        (map-set scripts { script-id: script-id }
          (merge script { total-shares-allocated: new-total })
        )
        (increment-author-script-count co-author)
        (ok true)
      )
    )
  )
)

;; Update the share allocation for an existing co-author.
;; Only the primary author may do this.
;; Returns: (ok true) on success.
(define-public (update-co-author-share
  (script-id     uint)
  (co-author     principal)
  (new-share-bps uint)
)
  (let ((caller tx-sender))
    (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
      (asserts! (is-primary-author script-id caller) ERR-NOT-AUTHORIZED)
      (asserts! (script-is-editable script-id)       ERR-SCRIPT-SOLD)
      (asserts! (> new-share-bps u0)                 ERR-INVALID-SHARE)
      (asserts! (< new-share-bps MAX-SHARES)         ERR-INVALID-SHARE)
      (let ((existing (unwrap!
              (map-get? co-authorships { script-id: script-id, author: co-author })
              ERR-CO-AUTHOR-NOT-FOUND)))
        (let (
          (old-share (get share-bps existing))
          (allocated (get total-shares-allocated script))
        )
          ;; new-total = allocated - old + new
          (let ((new-total (+ (- allocated old-share) new-share-bps)))
            (asserts! (< new-total MAX-SHARES) ERR-SHARES-EXCEED-MAX)
            (map-set co-authorships { script-id: script-id, author: co-author }
              (merge existing { share-bps: new-share-bps })
            )
            (map-set scripts { script-id: script-id }
              (merge script { total-shares-allocated: new-total })
            )
            (ok true)
          )
        )
      )
    )
  )
)

;; Remove a co-author entirely (primary author only).
;; Returns: (ok true) on success.
(define-public (remove-co-author
  (script-id uint)
  (co-author  principal)
)
  (let ((caller tx-sender))
    (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
      (asserts! (is-primary-author script-id caller) ERR-NOT-AUTHORIZED)
      (asserts! (script-is-editable script-id)       ERR-SCRIPT-SOLD)
      (let ((existing (unwrap!
              (map-get? co-authorships { script-id: script-id, author: co-author })
              ERR-CO-AUTHOR-NOT-FOUND)))
        (let (
          (old-share (get share-bps existing))
          (allocated (get total-shares-allocated script))
        )
          (map-delete co-authorships { script-id: script-id, author: co-author })
          (map-set scripts { script-id: script-id }
            (merge script { total-shares-allocated: (- allocated old-share) })
          )
          (ok true)
        )
      )
    )
  )
)

;; ------------------------------------
;; Option Agreements
;; ------------------------------------

;; Grant an option on a script to an optionee.
;; The option is recorded immediately; the optionee pays via pay-option-fee.
;;
;; option-price:    micro-STX the optionee will pay to secure the option
;; exercise-price:  micro-STX the optionee will pay to fully acquire rights
;; period-blocks:   number of Stacks blocks the option is valid for (min 144)
;; adaptation-type: ADAPT-* constant (1-6)
;;
;; Only the primary author may grant an option.
;; Only one active option is allowed per script.
;; Returns: (ok option-id) on success.
(define-public (grant-option
  (script-id       uint)
  (optionee        principal)
  (option-price    uint)
  (exercise-price  uint)
  (period-blocks   uint)
  (adaptation-type uint)
)
  (let (
    (caller    tx-sender)
    (now       stacks-block-height)
    (option-id (var-get next-option-id))
  )
    (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
      (asserts! (is-primary-author script-id caller)      ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status script) STATUS-ACTIVE) ERR-SCRIPT-OPTIONED)
      (asserts! (>= period-blocks MIN-OPTION-BLOCKS)      ERR-INVALID-PERIOD)
      (asserts! (> option-price u0)                       ERR-INVALID-PRICE)
      (asserts! (> exercise-price u0)                     ERR-INVALID-PRICE)
      (asserts!
        (and (>= adaptation-type ADAPT-FEATURE-FILM)
             (<= adaptation-type ADAPT-DIGITAL))
        ERR-INVALID-PRICE
      )
      (asserts!
        (is-none (map-get? script-active-option { script-id: script-id }))
        ERR-OPTION-ALREADY-ACTIVE
      )
      (let ((end-blk (+ now period-blocks)))
        (map-set options { option-id: option-id }
          {
            script-id:       script-id,
            optionee:        optionee,
            option-price:    option-price,
            exercise-price:  exercise-price,
            period-blocks:   period-blocks,
            start-block:     now,
            end-block:       end-blk,
            adaptation-type: adaptation-type,
            status:          OPTION-ACTIVE,
            exercised-at:    u0
          }
        )
        (map-set script-active-option { script-id: script-id } { option-id: option-id })
        (map-set scripts { script-id: script-id }
          (merge script { status: STATUS-OPTIONED })
        )
        (let ((opt-count (default-to { count: u0 }
                           (map-get? script-option-count { script-id: script-id }))))
          (map-set script-option-count { script-id: script-id }
            { count: (+ (get count opt-count) u1) }
          )
        )
        (var-set next-option-id (+ option-id u1))
        (ok option-id)
      )
    )
  )
)

;; The optionee pays the option-price, activating the option.
;; The primary author receives their proportional share immediately.
;; Co-author shares accumulate in the pending-proceeds pool.
;; Returns: (ok true) on success.
(define-public (pay-option-fee (option-id uint))
  (let (
    (caller tx-sender)
    (now    stacks-block-height)
  )
    (let ((opt (unwrap! (map-get? options { option-id: option-id }) ERR-OPTION-NOT-FOUND)))
      (asserts! (is-eq caller (get optionee opt))      ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status opt) OPTION-ACTIVE) ERR-OPTION-NOT-ACTIVE)
      (asserts! (< now (get end-block opt))             ERR-OPTION-EXPIRED)
      (let (
        (script-id   (get script-id opt))
        (total-price (get option-price opt))
      )
        (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
          (let (
            (allocated   (get total-shares-allocated script))
            (primary     (get primary-author script))
            (primary-bps (- MAX-SHARES allocated))
            (primary-amt (/ (* total-price primary-bps) MAX-SHARES))
            (co-pool     (- total-price primary-amt))
          )
            (unwrap! (stx-transfer? primary-amt caller primary) ERR-TRANSFER-FAILED)
            (if (> co-pool u0)
              (let ((existing (default-to { amount: u0 }
                                (map-get? pending-proceeds
                                  { script-id: script-id, recipient: primary }))))
                (map-set pending-proceeds { script-id: script-id, recipient: primary }
                  { amount: (+ (get amount existing) co-pool) }
                )
                (ok true)
              )
              (ok true)
            )
          )
        )
      )
    )
  )
)

;; Exercise an option: the optionee pays the exercise-price and acquires full rights.
;; Primary author's share is sent immediately; co-author shares go to the pool.
;; The script is marked SOLD and the option EXERCISED.
;; Returns: (ok true) on success.
(define-public (exercise-option (option-id uint))
  (let (
    (caller tx-sender)
    (now    stacks-block-height)
  )
    (let ((opt (unwrap! (map-get? options { option-id: option-id }) ERR-OPTION-NOT-FOUND)))
      (asserts! (is-eq caller (get optionee opt))      ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status opt) OPTION-ACTIVE) ERR-OPTION-NOT-ACTIVE)
      (asserts! (< now (get end-block opt))             ERR-OPTION-EXPIRED)
      (let (
        (script-id      (get script-id opt))
        (exercise-price (get exercise-price opt))
      )
        (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
          (let (
            (allocated   (get total-shares-allocated script))
            (primary     (get primary-author script))
            (primary-bps (- MAX-SHARES allocated))
            (primary-amt (/ (* exercise-price primary-bps) MAX-SHARES))
            (co-pool     (- exercise-price primary-amt))
          )
            (unwrap! (stx-transfer? primary-amt caller primary) ERR-TRANSFER-FAILED)
            (if (> co-pool u0)
              (let ((existing (default-to { amount: u0 }
                                (map-get? pending-proceeds
                                  { script-id: script-id, recipient: primary }))))
                (map-set pending-proceeds { script-id: script-id, recipient: primary }
                  { amount: (+ (get amount existing) co-pool) }
                )
                true
              )
              true
            )
            (map-set options { option-id: option-id }
              (merge opt { status: OPTION-EXERCISED, exercised-at: now })
            )
            (map-set scripts { script-id: script-id }
              (merge script { status: STATUS-SOLD })
            )
            (map-delete script-active-option { script-id: script-id })
            (ok true)
          )
        )
      )
    )
  )
)

;; Expire an option that has passed its end-block.
;; Anyone may call this to restore the script to ACTIVE status.
;; Returns: (ok true) on success.
(define-public (expire-option (option-id uint))
  (let (
    (caller tx-sender)
    (now    stacks-block-height)
  )
    (let ((opt (unwrap! (map-get? options { option-id: option-id }) ERR-OPTION-NOT-FOUND)))
      (asserts! (is-eq (get status opt) OPTION-ACTIVE) ERR-OPTION-NOT-ACTIVE)
      (asserts! (>= now (get end-block opt))            ERR-OPTION-NOT-ACTIVE)
      (let ((script-id (get script-id opt)))
        (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
          (map-set options { option-id: option-id }
            (merge opt { status: OPTION-EXPIRED })
          )
          (map-set scripts { script-id: script-id }
            (merge script { status: STATUS-ACTIVE })
          )
          (map-delete script-active-option { script-id: script-id })
          (ok true)
        )
      )
    )
  )
)

;; Cancel an option before it expires.
;; Either the primary author or the optionee may cancel.
;; Returns: (ok true) on success.
(define-public (cancel-option (option-id uint))
  (let (
    (caller tx-sender)
    (now    stacks-block-height)
  )
    (let ((opt (unwrap! (map-get? options { option-id: option-id }) ERR-OPTION-NOT-FOUND)))
      (asserts! (is-eq (get status opt) OPTION-ACTIVE) ERR-OPTION-NOT-ACTIVE)
      (let ((script-id (get script-id opt)))
        (asserts!
          (or
            (is-primary-author script-id caller)
            (is-eq caller (get optionee opt))
          )
          ERR-NOT-AUTHORIZED
        )
        (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
          (map-set options { option-id: option-id }
            (merge opt { status: OPTION-CANCELLED })
          )
          (map-set scripts { script-id: script-id }
            (merge script { status: STATUS-ACTIVE })
          )
          (map-delete script-active-option { script-id: script-id })
          (ok true)
        )
      )
    )
  )
)

;; ------------------------------------
;; Co-Author Proceeds Distribution
;; ------------------------------------

;; Distribute a co-author's portion of the pending-proceeds pool.
;; Called by the primary author for each co-author after collecting option/exercise funds.
;; Because Clarity maps cannot be enumerated, each co-author must be handled individually.
;;
;; co-amount = pool * (co-author share / total allocated shares)
;;
;; Returns: (ok co-amount) on success.
(define-public (distribute-co-author-proceeds
  (script-id uint)
  (co-author  principal)
)
  (let ((caller tx-sender))
    (asserts! (is-primary-author script-id caller) ERR-NOT-AUTHORIZED)
    (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
      (let ((co-entry (unwrap!
              (map-get? co-authorships { script-id: script-id, author: co-author })
              ERR-CO-AUTHOR-NOT-FOUND)))
        (let (
          (primary   (get primary-author script))
          (pool      (default-to { amount: u0 }
                       (map-get? pending-proceeds { script-id: script-id, recipient: (get primary-author script) })))
          (share-bps (get share-bps co-entry))
          (allocated (get total-shares-allocated script))
        )
          ;; co-amount = pool * (share / total-allocated)
          (let ((co-amount (if (> allocated u0)
                             (/ (* (get amount pool) share-bps) allocated)
                             u0)))
            (asserts! (> co-amount u0) ERR-INSUFFICIENT-FUNDS)
            (unwrap! (stx-transfer? co-amount caller co-author) ERR-TRANSFER-FAILED)
            (map-set pending-proceeds { script-id: script-id, recipient: primary }
              { amount: (- (get amount pool) co-amount) }
            )
            (ok co-amount)
          )
        )
      )
    )
  )
)

;; ------------------------------------
;; Ownership Transfer
;; ------------------------------------

;; Transfer primary authorship of a script to another principal.
;; Only allowed when the script is ACTIVE (not optioned, sold, or archived).
;; Returns: (ok true) on success.
(define-public (transfer-primary-authorship
  (script-id  uint)
  (new-author principal)
)
  (let ((caller tx-sender))
    (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
      (asserts! (is-primary-author script-id caller)      ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status script) STATUS-ACTIVE) ERR-SCRIPT-OPTIONED)
      (asserts! (not (is-eq new-author caller))           ERR-SELF-CO-AUTHOR)
      (map-set scripts { script-id: script-id }
        (merge script { primary-author: new-author })
      )
      (increment-author-script-count new-author)
      (ok true)
    )
  )
)

;; Archive a script (primary author only).
;; Archived scripts cannot be edited, optioned, or transferred.
;; Returns: (ok true) on success.
(define-public (archive-script (script-id uint))
  (let ((caller tx-sender))
    (let ((script (unwrap! (map-get? scripts { script-id: script-id }) ERR-SCRIPT-NOT-FOUND)))
      (asserts! (is-primary-author script-id caller)      ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status script) STATUS-ACTIVE) ERR-SCRIPT-OPTIONED)
      (map-set scripts { script-id: script-id }
        (merge script { status: STATUS-ARCHIVED })
      )
      (ok true)
    )
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; Get full script record by ID.
(define-read-only (get-script (script-id uint))
  (map-get? scripts { script-id: script-id })
)

;; Get a specific draft version.
(define-read-only (get-draft (script-id uint) (draft-number uint))
  (map-get? drafts { script-id: script-id, draft-number: draft-number })
)

;; Get the most recently submitted draft for a script.
(define-read-only (get-latest-draft (script-id uint))
  (match (map-get? scripts { script-id: script-id })
    script (map-get? drafts { script-id: script-id, draft-number: (get current-draft script) })
    none
  )
)

;; Get the co-authorship record for a specific author on a specific script.
(define-read-only (get-co-authorship (script-id uint) (author principal))
  (map-get? co-authorships { script-id: script-id, author: author })
)

;; Get the primary author's implicit share in basis points (= 10000 - total allocated).
(define-read-only (get-primary-author-share (script-id uint))
  (match (map-get? scripts { script-id: script-id })
    script (some (- MAX-SHARES (get total-shares-allocated script)))
    none
  )
)

;; Get an option record by ID.
(define-read-only (get-option (option-id uint))
  (map-get? options { option-id: option-id })
)

;; Get the currently active option for a script (if any).
(define-read-only (get-active-option (script-id uint))
  (match (map-get? script-active-option { script-id: script-id })
    active (map-get? options { option-id: (get option-id active) })
    none
  )
)

;; Get the total number of options ever created for a script.
(define-read-only (get-script-option-count (script-id uint))
  (default-to { count: u0 } (map-get? script-option-count { script-id: script-id }))
)

;; Get the number of scripts an author is associated with.
(define-read-only (get-author-script-count (author principal))
  (default-to { count: u0 } (map-get? author-script-count { author: author }))
)

;; Get the pending proceeds pool balance for a script / primary-author pair.
(define-read-only (get-pending-proceeds (script-id uint) (recipient principal))
  (default-to { amount: u0 } (map-get? pending-proceeds { script-id: script-id, recipient: recipient }))
)

;; Return true if an option is currently active and not yet expired.
(define-read-only (is-option-valid (option-id uint))
  (match (map-get? options { option-id: option-id })
    opt (and
          (is-eq (get status opt) OPTION-ACTIVE)
          (< stacks-block-height (get end-block opt))
        )
    false
  )
)

;; Next script ID to be assigned (useful for front-ends).
(define-read-only (get-next-script-id)
  (var-get next-script-id)
)

;; Next option ID to be assigned (useful for front-ends).
(define-read-only (get-next-option-id)
  (var-get next-option-id)
)

;; Convenience bundle: returns script metadata, co-authorship info for a given author,
;; the primary author's implicit share, the latest draft, and the active option.
(define-read-only (get-script-summary (script-id uint) (author principal))
  (match (map-get? scripts { script-id: script-id })
    script {
      script:        (some script),
      co-authorship: (map-get? co-authorships { script-id: script-id, author: author }),
      primary-share: (- MAX-SHARES (get total-shares-allocated script)),
      latest-draft:  (map-get? drafts { script-id: script-id, draft-number: (get current-draft script) }),
      active-option: (match (map-get? script-active-option { script-id: script-id })
                       active (map-get? options { option-id: (get option-id active) })
                       none
                     )
    }
    {
      script:        none,
      co-authorship: none,
      primary-share: u0,
      latest-draft:  none,
      active-option: none
    }
  )
)
