;; title: logistics-tracker
;; version: 1.0.0
;; summary: Logistics tracking and shipment management contract
;; description: Automates shipment tracking with IoT sensor integration, processes custody
;;              transfers, integrates with shipping platforms, and handles consumer verification

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-SHIPMENT-NOT-FOUND (err u201))
(define-constant ERR-INVALID-SHIPMENT-ID (err u202))
(define-constant ERR-INVALID-LOCATION (err u203))
(define-constant ERR-SHIPMENT-ALREADY-DELIVERED (err u204))
(define-constant ERR-UNAUTHORIZED-CARRIER (err u205))
(define-constant ERR-INVALID-SENSOR-DATA (err u206))
(define-constant ERR-CUSTODY-TRANSFER-FAILED (err u207))
(define-constant ERR-VERIFICATION-FAILED (err u208))
(define-constant ERR-INVALID-QR_CODE (err u209))
(define-constant ERR-PRODUCT-NOT_FOUND (err u210))

;; Shipment status constants
(define-constant STATUS-CREATED u0)
(define-constant STATUS-IN-TRANSIT u1)
(define-constant STATUS-DELIVERED u2)
(define-constant STATUS-DELAYED u3)
(define-constant STATUS-DAMAGED u4)
(define-constant STATUS-RETURNED u5)

;; data vars
(define-data-var next-shipment-id uint u1)
(define-data-var next-checkpoint-id uint u1)
(define-data-var contract-admin principal CONTRACT-OWNER)

;; data maps
(define-map shipments
  { shipment-id: uint }
  {
    product-id: uint,
    sender: principal,
    recipient: principal,
    carrier: principal,
    origin: (string-ascii 100),
    destination: (string-ascii 100),
    estimated-delivery: uint,
    actual-delivery: (optional uint),
    status: uint,
    tracking-number: (string-ascii 100),
    shipping-cost: uint,
    insurance-value: uint,
    created-at: uint,
    is-express: bool
  }
)

(define-map authorized-carriers
  { carrier: principal }
  { is-authorized: bool, registration-date: uint, carrier-name: (string-ascii 100) }
)

(define-map tracking-checkpoints
  { shipment-id: uint, checkpoint-id: uint }
  {
    location: (string-ascii 100),
    latitude: (string-ascii 20),
    longitude: (string-ascii 20),
    timestamp: uint,
    status: uint,
    notes: (string-ascii 300),
    recorder: principal,
    sensor-data: (optional (string-ascii 200))
  }
)

(define-map custody-transfers
  { shipment-id: uint, transfer-id: uint }
  {
    from-party: principal,
    to-party: principal,
    transfer-location: (string-ascii 100),
    transfer-time: uint,
    digital-signature: (buff 64),
    witness: (optional principal),
    condition-notes: (string-ascii 300),
    is-verified: bool
  }
)

(define-map sensor-readings
  { shipment-id: uint, reading-id: uint }
  {
    sensor-type: (string-ascii 50),
    reading-value: (string-ascii 50),
    unit: (string-ascii 20),
    timestamp: uint,
    location: (string-ascii 100),
    is-critical: bool,
    threshold-breach: bool
  }
)

(define-map consumer-verifications
  { verification-id: (string-ascii 100) }
  {
    product-id: uint,
    shipment-id: uint,
    consumer: principal,
    verification-time: uint,
    qr-code-hash: (buff 32),
    verification-method: (string-ascii 50),
    is-authentic: bool
  }
)

(define-map delivery-confirmations
  { shipment-id: uint }
  {
    delivered-by: principal,
    received-by: principal,
    delivery-location: (string-ascii 100),
    delivery-time: uint,
    recipient-signature: (buff 64),
    photo-hash: (optional (buff 32)),
    condition-rating: uint,
    feedback-notes: (string-ascii 300)
  }
)

;; public functions

;; Register a new carrier
(define-public (register-carrier (carrier principal) (carrier-name (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
    (map-set authorized-carriers 
      { carrier: carrier }
      { is-authorized: true, registration-date: stacks-block-height, carrier-name: carrier-name }
    )
    (ok true)
  )
)

;; Create a new shipment
(define-public (create-shipment
    (product-id uint)
    (recipient principal)
    (carrier principal)
    (origin (string-ascii 100))
    (destination (string-ascii 100))
    (estimated-delivery uint)
    (tracking-number (string-ascii 100))
    (shipping-cost uint)
    (insurance-value uint)
    (is-express bool)
  )
  (let (
    (shipment-id (var-get next-shipment-id))
    (sender tx-sender)
  )
    (asserts! (is-carrier-authorized carrier) ERR-UNAUTHORIZED-CARRIER)
    (asserts! (> (len origin) u0) ERR-INVALID-LOCATION)
    (asserts! (> (len destination) u0) ERR-INVALID-LOCATION)
    (asserts! (> estimated-delivery stacks-block-height) ERR-INVALID-SHIPMENT-ID)
    
    (map-set shipments
      { shipment-id: shipment-id }
      {
        product-id: product-id,
        sender: sender,
        recipient: recipient,
        carrier: carrier,
        origin: origin,
        destination: destination,
        estimated-delivery: estimated-delivery,
        actual-delivery: none,
        status: STATUS-CREATED,
        tracking-number: tracking-number,
        shipping-cost: shipping-cost,
        insurance-value: insurance-value,
        created-at: stacks-block-height,
        is-express: is-express
      }
    )
    
    (var-set next-shipment-id (+ shipment-id u1))
    (ok shipment-id)
  )
)

;; Add tracking checkpoint
(define-public (add-checkpoint
    (shipment-id uint)
    (location (string-ascii 100))
    (latitude (string-ascii 20))
    (longitude (string-ascii 20))
    (status uint)
    (notes (string-ascii 300))
    (sensor-data (optional (string-ascii 200)))
  )
  (let (
    (checkpoint-id (var-get next-checkpoint-id))
    (recorder tx-sender)
  )
    (asserts! (is-some (map-get? shipments { shipment-id: shipment-id })) ERR-SHIPMENT-NOT-FOUND)
    (asserts! (is-carrier-authorized recorder) ERR-UNAUTHORIZED-CARRIER)
    (asserts! (> (len location) u0) ERR-INVALID-LOCATION)
    
    (map-set tracking-checkpoints
      { shipment-id: shipment-id, checkpoint-id: checkpoint-id }
      {
        location: location,
        latitude: latitude,
        longitude: longitude,
        timestamp: stacks-block-height,
        status: status,
        notes: notes,
        recorder: recorder,
        sensor-data: sensor-data
      }
    )
    
    ;; Update shipment status
    (let (
      (shipment (unwrap! (map-get? shipments { shipment-id: shipment-id }) ERR-SHIPMENT-NOT-FOUND))
    )
      (map-set shipments
        { shipment-id: shipment-id }
        (merge shipment { status: status })
      )
    )
    
    (var-set next-checkpoint-id (+ checkpoint-id u1))
    (ok checkpoint-id)
  )
)

;; Record custody transfer
(define-public (record-custody-transfer
    (shipment-id uint)
    (transfer-id uint)
    (to-party principal)
    (transfer-location (string-ascii 100))
    (digital-signature (buff 64))
    (witness (optional principal))
    (condition-notes (string-ascii 300))
  )
  (let (
    (from-party tx-sender)
  )
    (asserts! (is-some (map-get? shipments { shipment-id: shipment-id })) ERR-SHIPMENT-NOT-FOUND)
    (asserts! (is-carrier-authorized from-party) ERR-UNAUTHORIZED-CARRIER)
    
    (map-set custody-transfers
      { shipment-id: shipment-id, transfer-id: transfer-id }
      {
        from-party: from-party,
        to-party: to-party,
        transfer-location: transfer-location,
        transfer-time: stacks-block-height,
        digital-signature: digital-signature,
        witness: witness,
        condition-notes: condition-notes,
        is-verified: false
      }
    )
    (ok true)
  )
)

;; Verify custody transfer
(define-public (verify-custody-transfer (shipment-id uint) (transfer-id uint))
  (let (
    (transfer (unwrap! (map-get? custody-transfers { shipment-id: shipment-id, transfer-id: transfer-id }) ERR-CUSTODY-TRANSFER-FAILED))
    (verifier tx-sender)
  )
    (asserts! (or 
      (is-eq verifier (get to-party transfer)) 
      (match (get witness transfer)
        witness-principal (is-eq verifier witness-principal)
        false
      )
    ) ERR-NOT-AUTHORIZED)
    
    (map-set custody-transfers
      { shipment-id: shipment-id, transfer-id: transfer-id }
      (merge transfer { is-verified: true })
    )
    (ok true)
  )
)

;; Record sensor reading
(define-public (record-sensor-reading
    (shipment-id uint)
    (reading-id uint)
    (sensor-type (string-ascii 50))
    (reading-value (string-ascii 50))
    (unit (string-ascii 20))
    (location (string-ascii 100))
    (is-critical bool)
    (threshold-breach bool)
  )
  (let (
    (recorder tx-sender)
  )
    (asserts! (is-some (map-get? shipments { shipment-id: shipment-id })) ERR-SHIPMENT-NOT-FOUND)
    (asserts! (is-carrier-authorized recorder) ERR-UNAUTHORIZED-CARRIER)
    
    (map-set sensor-readings
      { shipment-id: shipment-id, reading-id: reading-id }
      {
        sensor-type: sensor-type,
        reading-value: reading-value,
        unit: unit,
        timestamp: stacks-block-height,
        location: location,
        is-critical: is-critical,
        threshold-breach: threshold-breach
      }
    )
    (ok true)
  )
)

;; Consumer verification
(define-public (verify-product
    (verification-id (string-ascii 100))
    (product-id uint)
    (shipment-id uint)
    (qr-code-hash (buff 32))
    (verification-method (string-ascii 50))
  )
  (let (
    (consumer tx-sender)
  )
    (asserts! (is-some (map-get? shipments { shipment-id: shipment-id })) ERR-SHIPMENT-NOT-FOUND)
    
    (map-set consumer-verifications
      { verification-id: verification-id }
      {
        product-id: product-id,
        shipment-id: shipment-id,
        consumer: consumer,
        verification-time: stacks-block-height,
        qr-code-hash: qr-code-hash,
        verification-method: verification-method,
        is-authentic: true  ;; Simplified - would check against product registry
      }
    )
    (ok true)
  )
)

;; Confirm delivery
(define-public (confirm-delivery
    (shipment-id uint)
    (recipient-signature (buff 64))
    (delivery-location (string-ascii 100))
    (photo-hash (optional (buff 32)))
    (condition-rating uint)
    (feedback-notes (string-ascii 300))
  )
  (let (
    (deliverer tx-sender)
    (shipment (unwrap! (map-get? shipments { shipment-id: shipment-id }) ERR-SHIPMENT-NOT-FOUND))
  )
    (asserts! (is-carrier-authorized deliverer) ERR-UNAUTHORIZED-CARRIER)
    (asserts! (< condition-rating u6) ERR-INVALID-SHIPMENT-ID)  ;; Rating 1-5
    
    ;; Record delivery confirmation
    (map-set delivery-confirmations
      { shipment-id: shipment-id }
      {
        delivered-by: deliverer,
        received-by: (get recipient shipment),
        delivery-location: delivery-location,
        delivery-time: stacks-block-height,
        recipient-signature: recipient-signature,
        photo-hash: photo-hash,
        condition-rating: condition-rating,
        feedback-notes: feedback-notes
      }
    )
    
    ;; Update shipment status to delivered
    (map-set shipments
      { shipment-id: shipment-id }
      (merge shipment {
        status: STATUS-DELIVERED,
        actual-delivery: (some stacks-block-height)
      })
    )
    
    (ok true)
  )
)

;; read only functions

;; Get shipment details
(define-read-only (get-shipment (shipment-id uint))
  (map-get? shipments { shipment-id: shipment-id })
)

;; Get tracking checkpoint
(define-read-only (get-checkpoint (shipment-id uint) (checkpoint-id uint))
  (map-get? tracking-checkpoints { shipment-id: shipment-id, checkpoint-id: checkpoint-id })
)

;; Get custody transfer
(define-read-only (get-custody-transfer (shipment-id uint) (transfer-id uint))
  (map-get? custody-transfers { shipment-id: shipment-id, transfer-id: transfer-id })
)

;; Get sensor reading
(define-read-only (get-sensor-reading (shipment-id uint) (reading-id uint))
  (map-get? sensor-readings { shipment-id: shipment-id, reading-id: reading-id })
)

;; Get consumer verification
(define-read-only (get-verification (verification-id (string-ascii 100)))
  (map-get? consumer-verifications { verification-id: verification-id })
)

;; Get delivery confirmation
(define-read-only (get-delivery-confirmation (shipment-id uint))
  (map-get? delivery-confirmations { shipment-id: shipment-id })
)

;; Check if carrier is authorized
(define-read-only (is-carrier-authorized (carrier principal))
  (default-to false (get is-authorized (map-get? authorized-carriers { carrier: carrier })))
)

;; Get shipment tracking history
(define-read-only (get-tracking-history (shipment-id uint))
  (let (
    (shipment (map-get? shipments { shipment-id: shipment-id }))
  )
    {
      shipment-details: shipment,
      last-checkpoint: (map-get? tracking-checkpoints { shipment-id: shipment-id, checkpoint-id: (- (var-get next-checkpoint-id) u1) })
    }
  )
)

;; Get next shipment ID
(define-read-only (get-next-shipment-id)
  (var-get next-shipment-id)
)

;; Get shipment status
(define-read-only (get-shipment-status (shipment-id uint))
  (match (map-get? shipments { shipment-id: shipment-id })
    shipment (some (get status shipment))
    none
  )
)

;; Estimate delivery time
(define-read-only (estimate-delivery (shipment-id uint))
  (match (map-get? shipments { shipment-id: shipment-id })
    shipment (some (get estimated-delivery shipment))
    none
  )
)

;; Check if shipment is delivered
(define-read-only (is-shipment-delivered (shipment-id uint))
  (match (map-get? shipments { shipment-id: shipment-id })
    shipment (is-eq (get status shipment) STATUS-DELIVERED)
    false
  )
)

