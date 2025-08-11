(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-status (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-batch-expired (err u104))

(define-constant default-shelf-life u1440)

(define-map ProductShelfLife
    (string-ascii 64)
    uint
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
