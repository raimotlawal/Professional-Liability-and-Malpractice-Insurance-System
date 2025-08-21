;; Claims Management Contract

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-CLAIM-NOT-FOUND (err u201))
(define-constant ERR-INVALID-AMOUNT (err u202))
(define-constant ERR-INVALID-STATUS (err u203))
(define-constant ERR-POLICY-NOT-ACTIVE (err u204))

;; Data Variables
(define-data-var claim-counter uint u0)

;; Data Maps
(define-map claims
  { claim-id: uint }
  {
    policy-id: uint,
    claimant: principal,
    professional: principal,
    description: (string-ascii 500),
    claimed-amount: uint,
    approved-amount: uint,
    status: (string-ascii 20),
    filed-date: uint,
    investigation-notes: (string-ascii 1000),
    settlement-date: uint
  }
)

(define-map claim-investigations
  { claim-id: uint }
  {
    investigator: principal,
    start-date: uint,
    findings: (string-ascii 1000),
    recommendation: (string-ascii 200),
    completed: bool
  }
)

(define-map settlements
  { claim-id: uint }
  {
    settlement-amount: uint,
    settlement-date: uint,
    payment-method: (string-ascii 50),
    legal-costs: uint,
    notes: (string-ascii 500)
  }
)

(define-map professional-claims
  { professional: principal }
  { claim-ids: (list 100 uint) }
)

;; Read-only functions
(define-read-only (get-claim (claim-id uint))
  (map-get? claims { claim-id: claim-id })
)

(define-read-only (get-claim-investigation (claim-id uint))
  (map-get? claim-investigations { claim-id: claim-id })
)

(define-read-only (get-settlement (claim-id uint))
  (map-get? settlements { claim-id: claim-id })
)

(define-read-only (get-professional-claims (professional principal))
  (default-to { claim-ids: (list) }
    (map-get? professional-claims { professional: professional })
  )
)

(define-read-only (get-claims-by-status (status (string-ascii 20)))
  ;; This would return filtered claims in a real implementation
  ;; For now, returns true if status is valid
  (or
    (is-eq status "filed")
    (or (is-eq status "investigating")
    (or (is-eq status "approved")
    (or (is-eq status "denied")
    (or (is-eq status "settled")
        (is-eq status "closed")))))
  )
)

;; Public functions
(define-public (file-claim (policy-id uint) (professional principal) (description (string-ascii 500)) (claimed-amount uint))
  (let (
    (claim-id (+ (var-get claim-counter) u1))
  )
    (asserts! (> claimed-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> (len description) u0) ERR-INVALID-AMOUNT)

    ;; In a real implementation, we would check if policy is active via cross-contract call
    ;; For now, we assume the policy exists and is active

    (map-set claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        claimant: tx-sender,
        professional: professional,
        description: description,
        claimed-amount: claimed-amount,
        approved-amount: u0,
        status: "filed",
        filed-date: block-height,
        investigation-notes: "",
        settlement-date: u0
      }
    )

    ;; Update professional claims list
    (let (
      (current-claims (get claim-ids (get-professional-claims professional)))
      (updated-claims (unwrap! (as-max-len? (append current-claims claim-id) u100) ERR-INVALID-AMOUNT))
    )
      (map-set professional-claims
        { professional: professional }
        { claim-ids: updated-claims }
      )
    )

    (var-set claim-counter claim-id)
    (ok claim-id)
  )
)

(define-public (assign-investigator (claim-id uint) (investigator principal))
  (let (
    (claim (unwrap! (get-claim claim-id) ERR-CLAIM-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status claim) "filed") ERR-INVALID-STATUS)

    (map-set claims
      { claim-id: claim-id }
      (merge claim { status: "investigating" })
    )

    (map-set claim-investigations
      { claim-id: claim-id }
      {
        investigator: investigator,
        start-date: block-height,
        findings: "",
        recommendation: "",
        completed: false
      }
    )

    (ok true)
  )
)

(define-public (submit-investigation (claim-id uint) (findings (string-ascii 1000)) (recommendation (string-ascii 200)))
  (let (
    (investigation (unwrap! (get-claim-investigation claim-id) ERR-CLAIM-NOT-FOUND))
    (claim (unwrap! (get-claim claim-id) ERR-CLAIM-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get investigator investigation)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get completed investigation) false) ERR-INVALID-STATUS)

    (map-set claim-investigations
      { claim-id: claim-id }
      (merge investigation {
        findings: findings,
        recommendation: recommendation,
        completed: true
      })
    )

    (map-set claims
      { claim-id: claim-id }
      (merge claim {
        status: "investigated",
        investigation-notes: findings
      })
    )

    (ok true)
  )
)

(define-public (approve-claim (claim-id uint) (approved-amount uint))
  (let (
    (claim (unwrap! (get-claim claim-id) ERR-CLAIM-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status claim) "investigated") ERR-INVALID-STATUS)
    (asserts! (<= approved-amount (get claimed-amount claim)) ERR-INVALID-AMOUNT)

    (map-set claims
      { claim-id: claim-id }
      (merge claim {
        status: "approved",
        approved-amount: approved-amount
      })
    )

    (ok true)
  )
)

(define-public (deny-claim (claim-id uint) (reason (string-ascii 500)))
  (let (
    (claim (unwrap! (get-claim claim-id) ERR-CLAIM-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status claim) "investigated") ERR-INVALID-STATUS)

    (map-set claims
      { claim-id: claim-id }
      (merge claim {
        status: "denied",
        investigation-notes: reason
      })
    )

    (ok true)
  )
)

(define-public (settle-claim (claim-id uint) (settlement-amount uint) (legal-costs uint) (notes (string-ascii 500)))
  (let (
    (claim (unwrap! (get-claim claim-id) ERR-CLAIM-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status claim) "approved") ERR-INVALID-STATUS)
    (asserts! (<= settlement-amount (get approved-amount claim)) ERR-INVALID-AMOUNT)

    (map-set claims
      { claim-id: claim-id }
      (merge claim {
        status: "settled",
        settlement-date: block-height
      })
    )

    (map-set settlements
      { claim-id: claim-id }
      {
        settlement-amount: settlement-amount,
        settlement-date: block-height,
        payment-method: "blockchain",
        legal-costs: legal-costs,
        notes: notes
      }
    )

    (ok true)
  )
)

(define-public (close-claim (claim-id uint))
  (let (
    (claim (unwrap! (get-claim claim-id) ERR-CLAIM-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get status claim) "settled") (is-eq (get status claim) "denied")) ERR-INVALID-STATUS)

    (map-set claims
      { claim-id: claim-id }
      (merge claim { status: "closed" })
    )

    (ok true)
  )
)
