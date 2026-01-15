(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-status (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-batch-expired (err u104))

(define-constant default-shelf-life u1440)
(define-constant max-quality-score u1000)
(define-constant min-quality-score u0)
(define-constant optimal-temp-low 2)
(define-constant optimal-temp-high 8)
(define-constant optimal-humidity-low 85)
(define-constant optimal-humidity-high 95)
(define-constant temp-penalty-factor u10)
(define-constant humidity-penalty-factor u5)
(define-constant age-penalty-factor u2)

(define-map ProductShelfLife
    (string-ascii 64)
    uint
)

(define-map BatchQualityScore
    uint
    {
        current-score: uint,
        initial-score: uint,
        last-calculated: uint,
        temperature-violations: uint,
        humidity-violations: uint,
        quality-grade: (string-ascii 10),
    }
)

(define-map ProductOptimalConditions
    (string-ascii 64)
    {
        temp-min: int,
        temp-max: int,
        humidity-min: int,
        humidity-max: int,
        base-score: uint,
    }
)

(define-data-var next-batch-id uint u1)

(define-map ProduceBatches
    uint
    {
        farmer: principal,
        product-name: (string-ascii 64),
        quantity: uint,
        harvest-date: uint,
        status: (string-ascii 20),
        current-location: (string-ascii 100),
        temperature: int,
        humidity: int,
        last-updated: uint,
        certifications: (list 10 (string-ascii 32)),
        expiration-date: uint,
        is-expired: bool,
    }
)

(define-map FarmerProfiles
    principal
    {
        name: (string-ascii 64),
        location: (string-ascii 100),
        registration-date: uint,
        active: bool,
        total-batches: uint,
    }
)

(define-map TransportHistory
    uint
    (list
        50
        {
            timestamp: uint,
            location: (string-ascii 100),
            handler: principal,
            temperature: int,
        }
    )
)

(define-map BatchOwnershipHistory
    uint
    (list
        50
        {
            timestamp: uint,
            from-owner: principal,
            to-owner: principal,
        }
    )
)

(define-public (register-farmer
        (name (string-ascii 64))
        (location (string-ascii 100))
    )
    (let ((current-height stacks-block-height))
        (ok (map-set FarmerProfiles tx-sender {
            name: name,
            location: location,
            registration-date: current-height,
            active: true,
            total-batches: u0,
        }))
    )
)

(define-public (create-batch
        (product-name (string-ascii 64))
        (quantity uint)
        (temperature int)
        (humidity int)
        (location (string-ascii 100))
        (certifications (list 10 (string-ascii 32)))
    )
    (let (
            (batch-id (var-get next-batch-id))
            (current-height stacks-block-height)
            (shelf-life (default-to default-shelf-life
                (map-get? ProductShelfLife product-name)
            ))
            (expiration-date (+ current-height shelf-life))
        )
        (asserts! (is-some (map-get? FarmerProfiles tx-sender)) err-not-found)
        (asserts! (> quantity u0) err-invalid-input)
        (map-set ProduceBatches batch-id {
            farmer: tx-sender,
            product-name: product-name,
            quantity: quantity,
            harvest-date: current-height,
            status: "harvested",
            current-location: location,
            temperature: temperature,
            humidity: humidity,
            last-updated: current-height,
            certifications: certifications,
            expiration-date: expiration-date,
            is-expired: false,
        })
        (var-set next-batch-id (+ batch-id u1))
        (unwrap! (initialize-batch-quality batch-id product-name)
            err-invalid-input
        )
        (ok batch-id)
    )
)

(define-public (update-batch-status
        (batch-id uint)
        (new-status (string-ascii 20))
        (new-location (string-ascii 100))
        (temperature int)
    )
    (let (
            (batch (unwrap! (map-get? ProduceBatches batch-id) err-not-found))
            (current-height stacks-block-height)
        )
        (asserts!
            (or
                (is-eq tx-sender (get farmer batch))
                (is-eq tx-sender contract-owner)
            )
            err-owner-only
        )
        (map-set ProduceBatches batch-id
            (merge batch {
                status: new-status,
                current-location: new-location,
                temperature: temperature,
                last-updated: current-height,
            })
        )
        (unwrap! (update-quality-score batch-id temperature (get humidity batch))
            err-invalid-input
        )
        (ok true)
    )
)

(define-read-only (get-batch-details (batch-id uint))
    (map-get? ProduceBatches batch-id)
)

(define-read-only (get-farmer-profile (farmer principal))
    (map-get? FarmerProfiles farmer)
)

(define-public (add-transport-record
        (batch-id uint)
        (location (string-ascii 100))
        (temperature int)
    )
    (let (
            (current-height stacks-block-height)
            (batch (unwrap! (map-get? ProduceBatches batch-id) err-not-found))
            (current-history (default-to (list) (map-get? TransportHistory batch-id)))
        )
        (asserts! (< (len current-history) u50) err-invalid-input)
        (map-set TransportHistory batch-id
            (unwrap!
                (as-max-len?
                    (append current-history {
                        timestamp: current-height,
                        location: location,
                        handler: tx-sender,
                        temperature: temperature,
                    })
                    u50
                )
                err-invalid-input
            ))
        (ok true)
    )
)

(define-read-only (get-transport-history (batch-id uint))
    (map-get? TransportHistory batch-id)
)

(define-public (transfer-batch-owner
        (batch-id uint)
        (new-owner principal)
    )
    (let (
            (batch (unwrap! (map-get? ProduceBatches batch-id) err-not-found))
            (current-height stacks-block-height)
            (current-history (default-to (list) (map-get? BatchOwnershipHistory batch-id)))
        )
        (asserts!
            (or
                (is-eq tx-sender (get farmer batch))
                (is-eq tx-sender contract-owner)
            )
            err-owner-only
        )
        (asserts! (not (get is-expired batch)) err-batch-expired)
        (asserts! (not (is-eq new-owner (get farmer batch))) err-invalid-input)
        (map-set ProduceBatches batch-id
            (merge batch {
                farmer: new-owner,
                status: "transferred",
                last-updated: current-height,
            })
        )
        (map-set BatchOwnershipHistory batch-id
            (unwrap!
                (as-max-len?
                    (append current-history {
                        timestamp: current-height,
                        from-owner: (get farmer batch),
                        to-owner: new-owner,
                    })
                    u50
                )
                err-invalid-input
            ))
        (ok true)
    )
)

(define-read-only (get-batch-ownership-history (batch-id uint))
    (map-get? BatchOwnershipHistory batch-id)
)

(define-public (update-farmer-status
        (farmer principal)
        (active bool)
    )
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (match (map-get? FarmerProfiles farmer)
            profile (ok (map-set FarmerProfiles farmer (merge profile { active: active })))
            err-not-found
        )
    )
)

(define-public (set-product-shelf-life
        (product-name (string-ascii 64))
        (shelf-life-blocks uint)
    )
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> shelf-life-blocks u0) err-invalid-input)
        (ok (map-set ProductShelfLife product-name shelf-life-blocks))
    )
)

(define-read-only (check-batch-freshness (batch-id uint))
    (match (map-get? ProduceBatches batch-id)
        batch (ok {
            batch-id: batch-id,
            is-fresh: (and
                (not (get is-expired batch))
                (< stacks-block-height (get expiration-date batch))
            ),
            expiration-date: (get expiration-date batch),
            blocks-until-expiry: (if (< stacks-block-height (get expiration-date batch))
                (- (get expiration-date batch) stacks-block-height)
                u0
            ),
        })
        err-not-found
    )
)

(define-public (mark-batch-expired (batch-id uint))
    (let (
            (batch (unwrap! (map-get? ProduceBatches batch-id) err-not-found))
            (current-height stacks-block-height)
        )
        (asserts! (>= current-height (get expiration-date batch))
            err-invalid-input
        )
        (map-set ProduceBatches batch-id
            (merge batch {
                is-expired: true,
                status: "expired",
                last-updated: current-height,
            })
        )
        (ok true)
    )
)

(define-read-only (verify-batch-authenticity (batch-id uint))
    (match (map-get? ProduceBatches batch-id)
        batch (ok {
            authentic: true,
            farmer: (get farmer batch),
            harvest-date: (get harvest-date batch),
            certifications: (get certifications batch),
        })
        err-not-found
    )
)

(define-private (initialize-batch-quality
        (batch-id uint)
        (product-name (string-ascii 64))
    )
    (let (
            (optimal-conditions (default-to {
                temp-min: optimal-temp-low,
                temp-max: optimal-temp-high,
                humidity-min: optimal-humidity-low,
                humidity-max: optimal-humidity-high,
                base-score: max-quality-score,
            }
                (map-get? ProductOptimalConditions product-name)
            ))
            (initial-score (get base-score optimal-conditions))
        )
        (map-set BatchQualityScore batch-id {
            current-score: initial-score,
            initial-score: initial-score,
            last-calculated: stacks-block-height,
            temperature-violations: u0,
            humidity-violations: u0,
            quality-grade: "premium",
        })
        (ok true)
    )
)

(define-private (calculate-temperature-penalty
        (current-temp int)
        (optimal-min int)
        (optimal-max int)
    )
    (let ((temp-deviation (if (< current-temp optimal-min)
            (- optimal-min current-temp)
            (if (> current-temp optimal-max)
                (- current-temp optimal-max)
                0
            )
        )))
        (* (to-uint temp-deviation) temp-penalty-factor)
    )
)

(define-private (calculate-humidity-penalty
        (current-humidity int)
        (optimal-min int)
        (optimal-max int)
    )
    (let ((humidity-deviation (if (< current-humidity optimal-min)
            (- optimal-min current-humidity)
            (if (> current-humidity optimal-max)
                (- current-humidity optimal-max)
                0
            )
        )))
        (* (to-uint humidity-deviation) humidity-penalty-factor)
    )
)

(define-private (calculate-age-penalty
        (harvest-date uint)
        (current-height uint)
    )
    (* (- current-height harvest-date) age-penalty-factor)
)

(define-private (determine-quality-grade (score uint))
    (if (>= score u800)
        "premium"
        (if (>= score u600)
            "good"
            (if (>= score u400)
                "fair"
                "poor"
            )
        )
    )
)

(define-private (update-quality-score
        (batch-id uint)
        (current-temp int)
        (current-humidity int)
    )
    (let (
            (batch (unwrap! (map-get? ProduceBatches batch-id) err-not-found))
            (quality-data (unwrap! (map-get? BatchQualityScore batch-id) err-not-found))
            (product-name (get product-name batch))
            (optimal-conditions (default-to {
                temp-min: optimal-temp-low,
                temp-max: optimal-temp-high,
                humidity-min: optimal-humidity-low,
                humidity-max: optimal-humidity-high,
                base-score: max-quality-score,
            }
                (map-get? ProductOptimalConditions product-name)
            ))
            (temp-penalty (calculate-temperature-penalty current-temp
                (get temp-min optimal-conditions)
                (get temp-max optimal-conditions)
            ))
            (humidity-penalty (calculate-humidity-penalty current-humidity
                (get humidity-min optimal-conditions)
                (get humidity-max optimal-conditions)
            ))
            (age-penalty (calculate-age-penalty (get harvest-date batch) stacks-block-height))
            (total-penalty (+ temp-penalty (+ humidity-penalty age-penalty)))
            (new-score (if (>= (get current-score quality-data) total-penalty)
                (- (get current-score quality-data) total-penalty)
                min-quality-score
            ))
            (temp-violations (if (> temp-penalty u0)
                (+ (get temperature-violations quality-data) u1)
                (get temperature-violations quality-data)
            ))
            (humidity-violations (if (> humidity-penalty u0)
                (+ (get humidity-violations quality-data) u1)
                (get humidity-violations quality-data)
            ))
            (quality-grade (determine-quality-grade new-score))
        )
        (map-set BatchQualityScore batch-id {
            current-score: new-score,
            initial-score: (get initial-score quality-data),
            last-calculated: stacks-block-height,
            temperature-violations: temp-violations,
            humidity-violations: humidity-violations,
            quality-grade: quality-grade,
        })
        (ok true)
    )
)

(define-public (set-product-optimal-conditions
        (product-name (string-ascii 64))
        (temp-min int)
        (temp-max int)
        (humidity-min int)
        (humidity-max int)
        (base-score uint)
    )
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (< temp-min temp-max) err-invalid-input)
        (asserts! (< humidity-min humidity-max) err-invalid-input)
        (asserts! (<= base-score max-quality-score) err-invalid-input)
        (ok (map-set ProductOptimalConditions product-name {
            temp-min: temp-min,
            temp-max: temp-max,
            humidity-min: humidity-min,
            humidity-max: humidity-max,
            base-score: base-score,
        }))
    )
)

(define-public (recalculate-batch-quality (batch-id uint))
    (let ((batch (unwrap! (map-get? ProduceBatches batch-id) err-not-found)))
        (asserts!
            (or
                (is-eq tx-sender (get farmer batch))
                (is-eq tx-sender contract-owner)
            )
            err-owner-only
        )
        (update-quality-score batch-id (get temperature batch)
            (get humidity batch)
        )
    )
)

(define-read-only (get-batch-quality (batch-id uint))
    (map-get? BatchQualityScore batch-id)
)

(define-read-only (get-batch-quality-summary (batch-id uint))
    (match (map-get? BatchQualityScore batch-id)
        quality-data (ok {
            batch-id: batch-id,
            current-score: (get current-score quality-data),
            quality-grade: (get quality-grade quality-data),
            score-percentage: (/ (* (get current-score quality-data) u100) max-quality-score),
            degradation-percentage: (if (> (get initial-score quality-data) u0)
                (/
                    (*
                        (- (get initial-score quality-data)
                            (get current-score quality-data)
                        )
                        u100
                    )
                    (get initial-score quality-data)
                )
                u0
            ),
            total-violations: (+ (get temperature-violations quality-data)
                (get humidity-violations quality-data)
            ),
        })
        err-not-found
    )
)

(define-read-only (get-product-optimal-conditions (product-name (string-ascii 64)))
    (map-get? ProductOptimalConditions product-name)
)

(define-read-only (get-quality-insights (batch-id uint))
    (match (map-get? BatchQualityScore batch-id)
        quality-data (match (map-get? ProduceBatches batch-id)
            batch (ok {
                batch-id: batch-id,
                current-quality: (get quality-grade quality-data),
                score: (get current-score quality-data),
                freshness-remaining: (if (< stacks-block-height (get expiration-date batch))
                    (- (get expiration-date batch) stacks-block-height)
                    u0
                ),
                condition-violations: {
                    temperature: (get temperature-violations quality-data),
                    humidity: (get humidity-violations quality-data),
                },
                recommended-action: (if (< (get current-score quality-data) u400)
                    "urgent-sale"
                    (if (< (get current-score quality-data) u600)
                        "priority-sale"
                        "normal-handling"
                    )
                ),
            })
            err-not-found
        )
        err-not-found
    )
)

(define-read-only (get-batch-dashboard (batch-id uint))
    (match (map-get? ProduceBatches batch-id)
        batch (let (
                (expiration-date (get expiration-date batch))
                (is-fresh (and
                    (not (get is-expired batch))
                    (< stacks-block-height expiration-date)
                ))
                (blocks-until-expiry (if (< stacks-block-height expiration-date)
                    (- expiration-date stacks-block-height)
                    u0
                ))
                (quality (map-get? BatchQualityScore batch-id))
                (transport (map-get? TransportHistory batch-id))
            )
            (ok {
                batch-id: batch-id,
                product-name: (get product-name batch),
                quantity: (get quantity batch),
                status: (get status batch),
                current-location: (get current-location batch),
                farmer: (get farmer batch),
                expiration-date: expiration-date,
                is-expired: (get is-expired batch),
                is-fresh: is-fresh,
                blocks-until-expiry: blocks-until-expiry,
                quality: quality,
                transport-history: transport,
            })
        )
        err-not-found
    )
)
