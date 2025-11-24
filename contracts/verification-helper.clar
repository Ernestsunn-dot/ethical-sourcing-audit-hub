;; Verification Helper Contract
;; Provides additional verification and reporting utilities for ethical sourcing

;; Constants
(define-constant contract-admin tx-sender)
(define-constant err-admin-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-invalid-data (err u202))
(define-constant err-duplicate (err u203))

;; Data Variables
(define-data-var report-counter uint u0)
(define-data-var alert-counter uint u0)

;; Report types
(define-constant report-type-quality u1)
(define-constant report-type-safety u2)
(define-constant report-type-environmental u3)
(define-constant report-type-labor u4)

;; Alert severity levels
(define-constant severity-low u1)
(define-constant severity-medium u2)
(define-constant severity-high u3)
(define-constant severity-critical u4)

;; Data Maps

;; Verification reports
(define-map verification-reports
  { report-id: uint }
  {
    reporter: principal,
    subject-id: principal,
    report-type: uint,
    description: (string-ascii 500),
    evidence-hash: (buff 32),
    submitted-at: uint,
    verified: bool,
    verifier: (optional principal)
  }
)

;; Quality alerts
(define-map quality-alerts
  { alert-id: uint }
  {
    issuer: principal,
    affected-entity: principal,
    severity: uint,
    message: (string-ascii 300),
    issued-at: uint,
    resolved: bool,
    resolution-note: (optional (string-ascii 300))
  }
)

;; Certificate validation records
(define-map certificate-validations
  { certificate-hash: (buff 32) }
  {
    validator: principal,
    subject: principal,
    valid: bool,
    validated-at: uint,
    expiry: uint,
    notes: (string-ascii 200)
  }
)

;; Whistleblower reports (anonymous reporting)
(define-map whistleblower-reports
  { report-hash: (buff 32) }
  {
    submitted-at: uint,
    category: uint,
    severity: uint,
    investigated: bool,
    investigator: (optional principal)
  }
)

;; Authorized validators
(define-map authorized-validators
  { validator: principal }
  { 
    authorized: bool,
    specialization: (string-ascii 100),
    validation-count: uint
  }
)

;; Entity reputation scores
(define-map reputation-scores
  { entity: principal }
  {
    total-score: uint,
    positive-reports: uint,
    negative-reports: uint,
    last-updated: uint
  }
)

;; Read-only functions

(define-read-only (get-report (report-id uint))
  (ok (map-get? verification-reports { report-id: report-id }))
)

(define-read-only (get-alert (alert-id uint))
  (ok (map-get? quality-alerts { alert-id: alert-id }))
)

(define-read-only (get-certificate-validation (certificate-hash (buff 32)))
  (ok (map-get? certificate-validations { certificate-hash: certificate-hash }))
)

(define-read-only (get-whistleblower-report (report-hash (buff 32)))
  (ok (map-get? whistleblower-reports { report-hash: report-hash }))
)

(define-read-only (is-validator-authorized (validator principal))
  (default-to false (get authorized (map-get? authorized-validators { validator: validator })))
)

(define-read-only (get-reputation (entity principal))
  (ok (map-get? reputation-scores { entity: entity }))
)

(define-read-only (calculate-reputation-percentage (entity principal))
  (let (
    (reputation (map-get? reputation-scores { entity: entity }))
  )
    (match reputation
      rep-data
        (let (
          (total (+ (get positive-reports rep-data) (get negative-reports rep-data)))
        )
          (if (> total u0)
            (ok (/ (* (get positive-reports rep-data) u100) total))
            (ok u0)
          )
        )
      (ok u0)
    )
  )
)

(define-read-only (get-report-count)
  (ok (var-get report-counter))
)

(define-read-only (get-alert-count)
  (ok (var-get alert-counter))
)

;; Public functions

;; Authorize a validator
(define-public (authorize-validator (validator principal) (specialization (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender contract-admin) err-admin-only)
    (ok (map-set authorized-validators
      { validator: validator }
      { 
        authorized: true,
        specialization: specialization,
        validation-count: u0
      }
    ))
  )
)

;; Submit a verification report
(define-public (submit-report (subject-id principal) (report-type uint) 
                              (description (string-ascii 500)) (evidence-hash (buff 32)))
  (let ((report-id (+ (var-get report-counter) u1)))
    (asserts! (<= report-type report-type-labor) err-invalid-data)
    (asserts! (> (len description) u0) err-invalid-data)
    (map-set verification-reports
      { report-id: report-id }
      {
        reporter: tx-sender,
        subject-id: subject-id,
        report-type: report-type,
        description: description,
        evidence-hash: evidence-hash,
        submitted-at: stacks-block-height,
        verified: false,
        verifier: none
      }
    )
    (var-set report-counter report-id)
    (ok report-id)
  )
)

;; Verify a report (by authorized validator)
(define-public (verify-report (report-id uint) (is-valid bool))
  (let (
    (report (unwrap! (map-get? verification-reports { report-id: report-id }) err-not-found))
    (validator-info (map-get? authorized-validators { validator: tx-sender }))
  )
    (asserts! (is-validator-authorized tx-sender) err-admin-only)
    (map-set verification-reports
      { report-id: report-id }
      (merge report { 
        verified: is-valid,
        verifier: (some tx-sender)
      })
    )
    
    ;; Update validator count
    (match validator-info
      val-data
        (map-set authorized-validators
          { validator: tx-sender }
          (merge val-data { validation-count: (+ (get validation-count val-data) u1) })
        )
      false
    )
    
    ;; Update reputation
    (unwrap-panic (update-reputation (get subject-id report) is-valid))
    (ok true)
  )
)

;; Issue quality alert
(define-public (issue-alert (affected-entity principal) (severity uint) (message (string-ascii 300)))
  (let ((alert-id (+ (var-get alert-counter) u1)))
    (asserts! (is-validator-authorized tx-sender) err-admin-only)
    (asserts! (<= severity severity-critical) err-invalid-data)
    (map-set quality-alerts
      { alert-id: alert-id }
      {
        issuer: tx-sender,
        affected-entity: affected-entity,
        severity: severity,
        message: message,
        issued-at: stacks-block-height,
        resolved: false,
        resolution-note: none
      }
    )
    (var-set alert-counter alert-id)
    (ok alert-id)
  )
)

;; Resolve an alert
(define-public (resolve-alert (alert-id uint) (resolution-note (string-ascii 300)))
  (let ((alert (unwrap! (map-get? quality-alerts { alert-id: alert-id }) err-not-found)))
    (asserts! (or (is-eq tx-sender (get issuer alert)) (is-eq tx-sender contract-admin)) err-admin-only)
    (ok (map-set quality-alerts
      { alert-id: alert-id }
      (merge alert { 
        resolved: true,
        resolution-note: (some resolution-note)
      })
    ))
  )
)

;; Validate a certificate
(define-public (validate-certificate (certificate-hash (buff 32)) (subject principal) 
                                    (valid bool) (expiry uint) (notes (string-ascii 200)))
  (begin
    (asserts! (is-validator-authorized tx-sender) err-admin-only)
    (asserts! (is-none (map-get? certificate-validations { certificate-hash: certificate-hash })) err-duplicate)
    (ok (map-set certificate-validations
      { certificate-hash: certificate-hash }
      {
        validator: tx-sender,
        subject: subject,
        valid: valid,
        validated-at: stacks-block-height,
        expiry: expiry,
        notes: notes
      }
    ))
  )
)

;; Submit anonymous whistleblower report
(define-public (submit-whistleblower-report (report-hash (buff 32)) (category uint) (severity uint))
  (begin
    (asserts! (<= category report-type-labor) err-invalid-data)
    (asserts! (<= severity severity-critical) err-invalid-data)
    (asserts! (is-none (map-get? whistleblower-reports { report-hash: report-hash })) err-duplicate)
    (ok (map-set whistleblower-reports
      { report-hash: report-hash }
      {
        submitted-at: stacks-block-height,
        category: category,
        severity: severity,
        investigated: false,
        investigator: none
      }
    ))
  )
)

;; Assign investigator to whistleblower report
(define-public (assign-investigator (report-hash (buff 32)) (investigator principal))
  (let ((report (unwrap! (map-get? whistleblower-reports { report-hash: report-hash }) err-not-found)))
    (asserts! (is-eq tx-sender contract-admin) err-admin-only)
    (ok (map-set whistleblower-reports
      { report-hash: report-hash }
      (merge report { 
        investigated: true,
        investigator: (some investigator)
      })
    ))
  )
)

;; Private functions

(define-private (update-reputation (entity principal) (positive bool))
  (let (
    (current-rep (map-get? reputation-scores { entity: entity }))
  )
    (match current-rep
      rep-data
        (ok (map-set reputation-scores
          { entity: entity }
          {
            total-score: (if positive 
                           (+ (get total-score rep-data) u10)
                           (if (>= (get total-score rep-data) u5)
                             (- (get total-score rep-data) u5)
                             u0
                           )
                         ),
            positive-reports: (if positive (+ (get positive-reports rep-data) u1) (get positive-reports rep-data)),
            negative-reports: (if positive (get negative-reports rep-data) (+ (get negative-reports rep-data) u1)),
            last-updated: stacks-block-height
          }
        ))
      (ok (map-set reputation-scores
        { entity: entity }
        {
          total-score: (if positive u10 u0),
          positive-reports: (if positive u1 u0),
          negative-reports: (if positive u0 u1),
          last-updated: stacks-block-height
        }
      ))
    )
  )
)

