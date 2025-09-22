;; title: product-registry
;; version: 1.0.0
;; summary: Product registration and metadata management contract
;; description: Manages product registration with detailed metadata, batch creation,
;;              quality control checkpoints, certification records, and traceability queries

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-PRODUCT-NOT-FOUND (err u101))
(define-constant ERR-BATCH-NOT-FOUND (err u102))
(define-constant ERR-INVALID-PRODUCT-ID (err u103))
(define-constant ERR-INVALID-BATCH-ID (err u104))
(define-constant ERR-PRODUCT-ALREADY-EXISTS (err u105))
(define-constant ERR-BATCH-ALREADY-EXISTS (err u106))
(define-constant ERR-INVALID-CERTIFICATION (err u107))
(define-constant ERR-CERTIFICATION-EXPIRED (err u108))
(define-constant ERR-UNAUTHORIZED-MANUFACTURER (err u109))

;; data vars
(define-data-var next-product-id uint u1)
(define-data-var next-batch-id uint u1)
(define-data-var contract-admin principal CONTRACT-OWNER)

;; data maps
(define-map products
  { product-id: uint }
  {
    manufacturer: principal,
    product-name: (string-ascii 100),
    product-description: (string-ascii 500),
    manufacturing-location: (string-ascii 100),
    ingredients: (list 20 (string-ascii 50)),
    manufacturing-date: uint,
    expiry-date: (optional uint),
    category: (string-ascii 50),
    weight: uint,
    dimensions: (string-ascii 50),
    created-at: uint,
    is-active: bool
  }
)

(define-map product-batches
  { batch-id: uint }
  {
    product-id: uint,
    manufacturer: principal,
    batch-number: (string-ascii 50),
    quantity: uint,
    manufacturing-date: uint,
    quality-score: uint,
    quality-notes: (string-ascii 300),
    production-line: (string-ascii 50),
    supervisor: (string-ascii 100),
    created-at: uint,
    is-verified: bool
  }
)

(define-map certifications
  { product-id: uint, cert-id: (string-ascii 50) }
  {
    certification-name: (string-ascii 100),
    issuing-authority: (string-ascii 100),
    certificate-hash: (buff 32),
    issue-date: uint,
    expiry-date: uint,
    is-valid: bool
  }
)

(define-map authorized-manufacturers
  { manufacturer: principal }
  { is-authorized: bool, registration-date: uint }
)

(define-map product-ownership
  { product-id: uint }
  { owner: principal, transfer-history: (list 10 principal) }
)

;; Quality control checkpoints
(define-map quality-checkpoints
  { batch-id: uint, checkpoint-id: uint }
  {
    checkpoint-name: (string-ascii 100),
    inspector: principal,
    inspection-date: uint,
    passed: bool,
    notes: (string-ascii 300),
    test-results: (string-ascii 200)
  }
)

;; public functions

;; Register a new manufacturer
(define-public (register-manufacturer (manufacturer principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
    (map-set authorized-manufacturers 
      { manufacturer: manufacturer }
      { is-authorized: true, registration-date: stacks-block-height }
    )
    (ok true)
  )
)

;; Register a new product
(define-public (register-product 
    (product-name (string-ascii 100))
    (product-description (string-ascii 500))
    (manufacturing-location (string-ascii 100))
    (ingredients (list 20 (string-ascii 50)))
    (expiry-date (optional uint))
    (category (string-ascii 50))
    (weight uint)
    (dimensions (string-ascii 50))
  )
  (let (
    (product-id (var-get next-product-id))
    (manufacturer tx-sender)
  )
    (asserts! (is-manufacturer-authorized manufacturer) ERR-UNAUTHORIZED-MANUFACTURER)
    (asserts! (> (len product-name) u0) ERR-INVALID-PRODUCT-ID)
    
    (map-set products
      { product-id: product-id }
      {
        manufacturer: manufacturer,
        product-name: product-name,
        product-description: product-description,
        manufacturing-location: manufacturing-location,
        ingredients: ingredients,
        manufacturing-date: stacks-block-height,
        expiry-date: expiry-date,
        category: category,
        weight: weight,
        dimensions: dimensions,
        created-at: stacks-block-height,
        is-active: true
      }
    )
    
    (map-set product-ownership
      { product-id: product-id }
      { owner: manufacturer, transfer-history: (list manufacturer) }
    )
    
    (var-set next-product-id (+ product-id u1))
    (ok product-id)
  )
)

;; Create a production batch
(define-public (create-batch
    (product-id uint)
    (batch-number (string-ascii 50))
    (quantity uint)
    (quality-score uint)
    (quality-notes (string-ascii 300))
    (production-line (string-ascii 50))
    (supervisor (string-ascii 100))
  )
  (let (
    (batch-id (var-get next-batch-id))
    (manufacturer tx-sender)
  )
    (asserts! (is-some (map-get? products { product-id: product-id })) ERR-PRODUCT-NOT-FOUND)
    (asserts! (is-manufacturer-authorized manufacturer) ERR-UNAUTHORIZED-MANUFACTURER)
    (asserts! (> quantity u0) ERR-INVALID-BATCH-ID)
    (asserts! (<= quality-score u100) ERR-INVALID-BATCH-ID)
    
    (map-set product-batches
      { batch-id: batch-id }
      {
        product-id: product-id,
        manufacturer: manufacturer,
        batch-number: batch-number,
        quantity: quantity,
        manufacturing-date: stacks-block-height,
        quality-score: quality-score,
        quality-notes: quality-notes,
        production-line: production-line,
        supervisor: supervisor,
        created-at: stacks-block-height,
        is-verified: false
      }
    )
    
    (var-set next-batch-id (+ batch-id u1))
    (ok batch-id)
  )
)

;; Add certification to a product
(define-public (add-certification
    (product-id uint)
    (cert-id (string-ascii 50))
    (certification-name (string-ascii 100))
    (issuing-authority (string-ascii 100))
    (certificate-hash (buff 32))
    (expiry-date uint)
  )
  (let (
    (manufacturer tx-sender)
  )
    (asserts! (is-some (map-get? products { product-id: product-id })) ERR-PRODUCT-NOT-FOUND)
    (asserts! (is-manufacturer-authorized manufacturer) ERR-UNAUTHORIZED-MANUFACTURER)
    (asserts! (> expiry-date stacks-block-height) ERR-CERTIFICATION-EXPIRED)
    
    (map-set certifications
      { product-id: product-id, cert-id: cert-id }
      {
        certification-name: certification-name,
        issuing-authority: issuing-authority,
        certificate-hash: certificate-hash,
        issue-date: stacks-block-height,
        expiry-date: expiry-date,
        is-valid: true
      }
    )
    (ok true)
  )
)

;; Add quality checkpoint to a batch
(define-public (add-quality-checkpoint
    (batch-id uint)
    (checkpoint-id uint)
    (checkpoint-name (string-ascii 100))
    (passed bool)
    (notes (string-ascii 300))
    (test-results (string-ascii 200))
  )
  (let (
    (inspector tx-sender)
  )
    (asserts! (is-some (map-get? product-batches { batch-id: batch-id })) ERR-BATCH-NOT-FOUND)
    (asserts! (is-manufacturer-authorized inspector) ERR-UNAUTHORIZED-MANUFACTURER)
    
    (map-set quality-checkpoints
      { batch-id: batch-id, checkpoint-id: checkpoint-id }
      {
        checkpoint-name: checkpoint-name,
        inspector: inspector,
        inspection-date: stacks-block-height,
        passed: passed,
        notes: notes,
        test-results: test-results
      }
    )
    (ok true)
  )
)

;; Verify a batch
(define-public (verify-batch (batch-id uint))
  (let (
    (batch (unwrap! (map-get? product-batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND))
    (verifier tx-sender)
  )
    (asserts! (is-manufacturer-authorized verifier) ERR-UNAUTHORIZED-MANUFACTURER)
    
    (map-set product-batches
      { batch-id: batch-id }
      (merge batch { is-verified: true })
    )
    (ok true)
  )
)

;; Transfer product ownership
(define-public (transfer-product (product-id uint) (new-owner principal))
  (let (
    (current-ownership (unwrap! (map-get? product-ownership { product-id: product-id }) ERR-PRODUCT-NOT-FOUND))
    (current-owner (get owner current-ownership))
    (transfer-history (get transfer-history current-ownership))
  )
    (asserts! (is-eq tx-sender current-owner) ERR-NOT-AUTHORIZED)
    
    (map-set product-ownership
      { product-id: product-id }
      {
        owner: new-owner,
        transfer-history: (unwrap! (as-max-len? (append transfer-history new-owner) u10) ERR-NOT-AUTHORIZED)
      }
    )
    (ok true)
  )
)

;; read only functions

;; Get product details
(define-read-only (get-product (product-id uint))
  (map-get? products { product-id: product-id })
)

;; Get batch details
(define-read-only (get-batch (batch-id uint))
  (map-get? product-batches { batch-id: batch-id })
)

;; Get certification
(define-read-only (get-certification (product-id uint) (cert-id (string-ascii 50)))
  (map-get? certifications { product-id: product-id, cert-id: cert-id })
)

;; Get quality checkpoint
(define-read-only (get-quality-checkpoint (batch-id uint) (checkpoint-id uint))
  (map-get? quality-checkpoints { batch-id: batch-id, checkpoint-id: checkpoint-id })
)

;; Get product ownership
(define-read-only (get-product-ownership (product-id uint))
  (map-get? product-ownership { product-id: product-id })
)

;; Check if manufacturer is authorized
(define-read-only (is-manufacturer-authorized (manufacturer principal))
  (default-to false (get is-authorized (map-get? authorized-manufacturers { manufacturer: manufacturer })))
)

;; Get next product ID
(define-read-only (get-next-product-id)
  (var-get next-product-id)
)

;; Get next batch ID
(define-read-only (get-next-batch-id)
  (var-get next-batch-id)
)

;; Validate product certificate
(define-read-only (is-certificate-valid (product-id uint) (cert-id (string-ascii 50)))
  (match (map-get? certifications { product-id: product-id, cert-id: cert-id })
    cert (and (get is-valid cert) (< stacks-block-height (get expiry-date cert)))
    false
  )
)

;; Get product traceability
(define-read-only (get-product-trace (product-id uint))
  (let (
    (product (map-get? products { product-id: product-id }))
    (ownership (map-get? product-ownership { product-id: product-id }))
  )
    {
      product-details: product,
      ownership-history: ownership
    }
  )
)

