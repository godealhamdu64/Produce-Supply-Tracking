;; Supplier Verification and Rating System (independent)
;; Clarity v3 compliant

(define-constant ERR-NOT-ADMIN (err u100))
(define-constant ERR-ALREADY-REGISTERED (err u101))
(define-constant ERR-NOT-REGISTERED (err u102))
(define-constant ERR-ALREADY-VERIFIED (err u103))
(define-constant ERR-NOT-VERIFIED (err u104))
(define-constant ERR-INVALID-INPUT (err u105))
(define-constant ERR-NOT-AUTHORIZED (err u106))

(define-constant WEIGHT-RELIABILITY u40)
(define-constant WEIGHT-TIMELINESS u30)
(define-constant WEIGHT-QUALITY u30)

;; Admin bootstrap
(define-data-var admins-initialized bool false)
(define-map admins
  { account: principal }
  { enabled: bool }
)

(define-read-only (is-admin (who principal))
  (let ((entry (map-get? admins { account: who })))
    (match entry
      entry-data (get enabled entry-data)
      false
    )
  )
)

(define-public (init-admin)
  (begin
    (asserts! (not (var-get admins-initialized)) (err u400))
    (map-insert admins { account: tx-sender } { enabled: true })
    (var-set admins-initialized true)
    (ok true)
  )
)

(define-public (add-admin (who principal))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-ADMIN)
    (map-set admins { account: who } { enabled: true })
    (ok true)
  )
)

(define-public (remove-admin (who principal))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-ADMIN)
    (map-delete admins { account: who })
    (ok true)
  )
)

;; Supplier registry
(define-map suppliers
  { supplier: principal }
  {
    role: (string-ascii 32),
    verified: bool,
    registered-at: uint,
  }
)

(define-public (register-supplier (role (string-ascii 32)))
  (begin
    (asserts! (is-none (map-get? suppliers { supplier: tx-sender }))
      ERR-ALREADY-REGISTERED
    )
    (map-insert suppliers { supplier: tx-sender } {
      role: role,
      verified: false,
      registered-at: stacks-block-height,
    })
    (ok true)
  )
)

(define-public (verify-supplier (who principal))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-ADMIN)
    (let ((maybe (map-get? suppliers { supplier: who })))
      (match maybe
        s (begin
          (asserts! (not (get verified s)) ERR-ALREADY-VERIFIED)
          (map-set suppliers { supplier: who } {
            role: (get role s),
            verified: true,
            registered-at: (get registered-at s),
          })
          (ok true)
        )
        ERR-NOT-REGISTERED
      )
    )
  )
)

(define-read-only (get-supplier (who principal))
  (map-get? suppliers { supplier: who })
)

;; Metrics and ratings
(define-map metrics
  { supplier: principal }
  {
    total: uint,
    on-time: uint,
    delays: uint,
    quality-sum: uint, ;; sum of 0..100 scores
    incidents: uint,
    last-updated: uint,
  }
)

(define-private (ensure-metrics (who principal))
  (let ((m (map-get? metrics { supplier: who })))
    (if (is-some m)
      true
      (begin
        (map-insert metrics { supplier: who } {
          total: u0,
          on-time: u0,
          delays: u0,
          quality-sum: u0,
          incidents: u0,
          last-updated: stacks-block-height,
        })
        true
      )
    )
  )
)

(define-read-only (can-report
    (supplier principal)
    (reporter principal)
  )
  ;; Allow self-reporting or admin reporting
  (or (is-eq supplier reporter) (is-admin reporter))
)

(define-public (submit-metrics
    (supplier principal)
    (delivered-on-time bool)
    (quality-score uint) ;; expected 0..100
    (condition-incident bool)
  )
  (begin
    ;; authorization
    (asserts! (can-report supplier tx-sender) ERR-NOT-AUTHORIZED)
    ;; supplier must be registered and verified
    (asserts! (is-some (map-get? suppliers { supplier: supplier }))
      ERR-NOT-REGISTERED
    )
    (let ((s (unwrap-panic (map-get? suppliers { supplier: supplier }))))
      (asserts! (get verified s) ERR-NOT-VERIFIED)
    )
    ;; input validation
    (asserts! (<= quality-score u100) ERR-INVALID-INPUT)
    (ensure-metrics supplier)
    (let (
        (m (unwrap-panic (map-get? metrics { supplier: supplier })))
        (new-total (+ (get total m) u1))
        (new-on-time (+ (get on-time m)
          (if delivered-on-time
            u1
            u0
          )))
        (new-delays (+ (get delays m)
          (if delivered-on-time
            u0
            u1
          )))
        (new-quality-sum (+ (get quality-sum m) quality-score))
        (new-incidents (+ (get incidents m)
          (if condition-incident
            u1
            u0
          )))
      )
      (map-set metrics { supplier: supplier } {
        total: new-total,
        on-time: new-on-time,
        delays: new-delays,
        quality-sum: new-quality-sum,
        incidents: new-incidents,
        last-updated: stacks-block-height,
      })
      (ok (compute-reputation-internal new-total new-on-time new-quality-sum
        new-incidents
      ))
    )
  )
)

(define-read-only (get-metrics (who principal))
  (map-get? metrics { supplier: who })
)

;; Compute fractional 0..10000 (basis points) safely. If total=0, return 0.
(define-read-only (rate-bps
    (num uint)
    (den uint)
  )
  (if (is-eq den u0)
    u0
    (/ (* num u10000) den)
  )
)

(define-read-only (compute-reputation (who principal))
  (let ((m (map-get? metrics { supplier: who })))
    (match m
      md (ok (compute-reputation-internal (get total md) (get on-time md)
        (get quality-sum md) (get incidents md)
      ))
      (ok u0)
    )
  )
)

(define-read-only (compute-reputation-internal
    (total uint)
    (on-time uint)
    (quality-sum uint)
    (incidents uint)
  )
  (let (
      (reliability-bps (if (is-eq total u0)
        u0
        (rate-bps (- total incidents) total)
      )) ;; 0..10000
      (timeliness-bps (rate-bps on-time total)) ;; 0..10000
      (avg-quality-bps (if (is-eq total u0)
        u0
        (* (rate-bps quality-sum total) u100)
      )) ;; quality-sum/total gives 0..100; scale to 0..10000
      (weighted (+
        (+ (* reliability-bps WEIGHT-RELIABILITY)
          (* timeliness-bps WEIGHT-TIMELINESS)
        )
        (* avg-quality-bps WEIGHT-QUALITY)
      ))
      ;; 0..10000*100 = 1,000,000
      (score (/ weighted u1000)) ;; normalize to 0..1000
    )
    score
  )
)

(define-read-only (get-supplier-insights (who principal))
  (match (map-get? suppliers { supplier: who })
    sdata (match (map-get? metrics { supplier: who })
      md (let (
          (total (get total md))
          (on-time (get on-time md))
          (incidents (get incidents md))
          (quality-sum (get quality-sum md))
          (reliability (if (is-eq total u0)
            u0
            (rate-bps (- total incidents) total)
          ))
          (timeliness (rate-bps on-time total))
          (quality (if (is-eq total u0)
            u0
            (* (rate-bps quality-sum total) u100)
          ))
          (rep (compute-reputation-internal total on-time quality-sum incidents))
        )
        (some {
          supplier: who,
          role: (get role sdata),
          verified: (get verified sdata),
          totals: {
            handlings: total,
            onTime: on-time,
            incidents: incidents,
          },
          ratesBps: {
            reliability: reliability,
            timeliness: timeliness,
            quality: quality,
          },
          reputation: rep,
        })
      )
      (some {
        supplier: who,
        role: (get role sdata),
        verified: (get verified sdata),
        totals: {
          handlings: u0,
          onTime: u0,
          incidents: u0,
        },
        ratesBps: {
          reliability: u0,
          timeliness: u0,
          quality: u0,
        },
        reputation: u0,
      })
    )
    none
  )
)
