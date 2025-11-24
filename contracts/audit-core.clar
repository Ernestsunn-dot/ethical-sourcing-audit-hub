;; Ethical Sourcing Audit Hub - Core Contract
;; Manages supplier certifications, audits, product tracking, and compliance badges

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-expired (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-input (err u105))
(define-constant err-not-certified (err u106))
(define-constant err-invalid-status (err u107))

;; Data Variables
(define-data-var audit-counter uint u0)
(define-data-var product-counter uint u0)
(define-data-var badge-counter uint u0)

;; Supplier certification status types
(define-constant status-pending u0)
(define-constant status-active u1)
(define-constant status-suspended u2)
(define-constant status-revoked u3)

;; Data Maps

;; Supplier certifications
(define-map suppliers
  { supplier-id: principal }
  {
    name: (string-ascii 100),
    certification-type: (string-ascii 50),
    certified-at: uint,
    expires-at: uint,
    status: uint,
    auditor: principal
  }
)

;; Audit records
(define-map audits
  { audit-id: uint }
  {
    supplier-id: principal,
    auditor: principal,
    audit-date: uint,
    passed: bool,
    score: uint,
    findings: (string-ascii 500),
    next-audit-due: uint
  }
)

;; Product tracking (chain of custody)
(define-map products
  { product-id: uint }
  {
    supplier-id: principal,
    product-name: (string-ascii 100),
    batch-number: (string-ascii 50),
    origin: (string-ascii 100),
    certified-at: uint,
    current-holder: principal,
    verified: bool
  }
)

;; Compliance badges
(define-map badges
  { badge-id: uint }
  {
    supplier-id: principal,
    badge-type: (string-ascii 50),
    issued-at: uint,
    valid-until: uint,
    issuer: principal,
    active: bool
  }
)

;; Authorized auditors
(define-map auditors
  { auditor: principal }
  { authorized: bool, name: (string-ascii 100) }
)

;; Product custody history
(define-map custody-history
  { product-id: uint, transfer-index: uint }
  {
    from-holder: principal,
    to-holder: principal,
    transferred-at: uint,
    location: (string-ascii 100)
  }
)

;; Transfer counter per product
(define-map product-transfer-count
  { product-id: uint }
  { count: uint }
)

;; Read-only functions

(define-read-only (get-supplier (supplier-id principal))
  (ok (map-get? suppliers { supplier-id: supplier-id }))
)

(define-read-only (get-audit (audit-id uint))
  (ok (map-get? audits { audit-id: audit-id }))
)

(define-read-only (get-product (product-id uint))
  (ok (map-get? products { product-id: product-id }))
)

(define-read-only (get-badge (badge-id uint))
  (ok (map-get? badges { badge-id: badge-id }))
)

(define-read-only (is-auditor-authorized (auditor principal))
  (default-to false (get authorized (map-get? auditors { auditor: auditor })))
)

(define-read-only (is-supplier-certified (supplier-id principal))
  (let ((supplier (map-get? suppliers { supplier-id: supplier-id })))
    (match supplier
      supplier-data
        (and 
          (is-eq (get status supplier-data) status-active)
          (> (get expires-at supplier-data) stacks-block-height)
        )
      false
    )
  )
)

(define-read-only (get-custody-record (product-id uint) (transfer-index uint))
  (ok (map-get? custody-history { product-id: product-id, transfer-index: transfer-index }))
)

(define-read-only (get-transfer-count (product-id uint))
  (ok (default-to u0 (get count (map-get? product-transfer-count { product-id: product-id }))))
)

;; Public functions

;; Register a new supplier with certification
(define-public (register-supplier (supplier-id principal) (name (string-ascii 100)) 
                                  (certification-type (string-ascii 50)) (validity-period uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? suppliers { supplier-id: supplier-id })) err-already-exists)
    (asserts! (> validity-period u0) err-invalid-input)
    (ok (map-set suppliers
      { supplier-id: supplier-id }
      {
        name: name,
        certification-type: certification-type,
        certified-at: stacks-block-height,
        expires-at: (+ stacks-block-height validity-period),
        status: status-active,
        auditor: tx-sender
      }
    ))
  )
)

;; Update supplier certification status
(define-public (update-supplier-status (supplier-id principal) (new-status uint))
  (let ((supplier (unwrap! (map-get? suppliers { supplier-id: supplier-id }) err-not-found)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-status status-revoked) err-invalid-status)
    (ok (map-set suppliers
      { supplier-id: supplier-id }
      (merge supplier { status: new-status })
    ))
  )
)

;; Authorize an auditor
(define-public (authorize-auditor (auditor principal) (name (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set auditors
      { auditor: auditor }
      { authorized: true, name: name }
    ))
  )
)

;; Record an audit
(define-public (record-audit (supplier-id principal) (passed bool) (score uint) 
                            (findings (string-ascii 500)) (next-audit-period uint))
  (let ((audit-id (+ (var-get audit-counter) u1)))
    (asserts! (is-auditor-authorized tx-sender) err-unauthorized)
    (asserts! (is-some (map-get? suppliers { supplier-id: supplier-id })) err-not-found)
    (asserts! (<= score u100) err-invalid-input)
    (map-set audits
      { audit-id: audit-id }
      {
        supplier-id: supplier-id,
        auditor: tx-sender,
        audit-date: stacks-block-height,
        passed: passed,
        score: score,
        findings: findings,
        next-audit-due: (+ stacks-block-height next-audit-period)
      }
    )
    (var-set audit-counter audit-id)
    (ok audit-id)
  )
)

;; Register a certified product
(define-public (register-product (supplier-id principal) (product-name (string-ascii 100))
                                (batch-number (string-ascii 50)) (origin (string-ascii 100)))
  (let ((product-id (+ (var-get product-counter) u1)))
    (asserts! (is-supplier-certified supplier-id) err-not-certified)
    (map-set products
      { product-id: product-id }
      {
        supplier-id: supplier-id,
        product-name: product-name,
        batch-number: batch-number,
        origin: origin,
        certified-at: stacks-block-height,
        current-holder: supplier-id,
        verified: true
      }
    )
    (map-set product-transfer-count { product-id: product-id } { count: u0 })
    (var-set product-counter product-id)
    (ok product-id)
  )
)

;; Transfer product custody
(define-public (transfer-custody (product-id uint) (new-holder principal) (location (string-ascii 100)))
  (let (
    (product (unwrap! (map-get? products { product-id: product-id }) err-not-found))
    (current-count (default-to u0 (get count (map-get? product-transfer-count { product-id: product-id }))))
  )
    (asserts! (is-eq tx-sender (get current-holder product)) err-unauthorized)
    (asserts! (get verified product) err-invalid-status)
    
    ;; Record custody history
    (map-set custody-history
      { product-id: product-id, transfer-index: current-count }
      {
        from-holder: tx-sender,
        to-holder: new-holder,
        transferred-at: stacks-block-height,
        location: location
      }
    )
    
    ;; Update product holder
    (map-set products
      { product-id: product-id }
      (merge product { current-holder: new-holder })
    )
    
    ;; Increment transfer count
    (map-set product-transfer-count 
      { product-id: product-id } 
      { count: (+ current-count u1) }
    )
    (ok true)
  )
)

;; Issue compliance badge
(define-public (issue-badge (supplier-id principal) (badge-type (string-ascii 50)) (validity-period uint))
  (let ((badge-id (+ (var-get badge-counter) u1)))
    (asserts! (is-auditor-authorized tx-sender) err-unauthorized)
    (asserts! (is-supplier-certified supplier-id) err-not-certified)
    (asserts! (> validity-period u0) err-invalid-input)
    (map-set badges
      { badge-id: badge-id }
      {
        supplier-id: supplier-id,
        badge-type: badge-type,
        issued-at: stacks-block-height,
        valid-until: (+ stacks-block-height validity-period),
        issuer: tx-sender,
        active: true
      }
    )
    (var-set badge-counter badge-id)
    (ok badge-id)
  )
)

;; Revoke a badge
(define-public (revoke-badge (badge-id uint))
  (let ((badge (unwrap! (map-get? badges { badge-id: badge-id }) err-not-found)))
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get issuer badge))) err-unauthorized)
    (ok (map-set badges
      { badge-id: badge-id }
      (merge badge { active: false })
    ))
  )
)

;; Verify product authenticity
(define-public (verify-product (product-id uint))
  (let ((product (unwrap! (map-get? products { product-id: product-id }) err-not-found)))
    (asserts! (is-auditor-authorized tx-sender) err-unauthorized)
    (ok (and 
      (get verified product)
      (is-supplier-certified (get supplier-id product))
    ))
  )
)

