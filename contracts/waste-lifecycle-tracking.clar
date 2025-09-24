;; Waste Lifecycle Tracking Contract
;; QR code and RFID tracking of materials from production through disposal and recycling
;; This contract manages the complete journey of materials with immutable tracking

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-MATERIAL-NOT-FOUND (err u101))
(define-constant ERR-INVALID-STATUS (err u102))
(define-constant ERR-ALREADY-EXISTS (err u103))
(define-constant ERR-INVALID-OWNER (err u104))
(define-constant ERR-INVALID-TRANSITION (err u105))
(define-constant ERR-INSUFFICIENT-PERMISSIONS (err u106))
(define-constant ERR-INVALID-MATERIAL-TYPE (err u107))
(define-constant ERR-EXPIRED-MATERIAL (err u108))

;; Material Status Constants
(define-constant STATUS-CREATED u0)
(define-constant STATUS-IN-TRANSIT u1)
(define-constant STATUS-RECEIVED u2)
(define-constant STATUS-PROCESSING u3)
(define-constant STATUS-READY-FOR-DISPOSAL u4)
(define-constant STATUS-DISPOSED u5)
(define-constant STATUS-RECYCLED u6)
(define-constant STATUS-UPCYCLED u7)

;; Material Types
(define-constant TYPE-PLASTIC u1)
(define-constant TYPE-METAL u2)
(define-constant TYPE-GLASS u3)
(define-constant TYPE-PAPER u4)
(define-constant TYPE-ELECTRONIC u5)
(define-constant TYPE-ORGANIC u6)
(define-constant TYPE-TEXTILE u7)
(define-constant TYPE-COMPOSITE u8)

;; Contract Owner
(define-data-var contract-owner principal tx-sender)

;; Material Counter
(define-data-var material-counter uint u0)

;; Data Maps

;; Core material information
(define-map materials
  { material-id: uint }
  {
    owner: principal,
    creator: principal,
    material-type: uint,
    weight: uint,
    status: uint,
    qr-code: (string-ascii 64),
    rfid-tag: (string-ascii 32),
    creation-time: uint,
    last-updated: uint,
    location: (string-ascii 128),
    description: (string-ascii 256),
    expiry-date: (optional uint),
    carbon-footprint: uint,
    recyclable: bool,
    hazardous: bool
  }
)

;; Material status history tracking
(define-map material-history
  { material-id: uint, sequence: uint }
  {
    status: uint,
    timestamp: uint,
    location: (string-ascii 128),
    updated-by: principal,
    notes: (string-ascii 256)
  }
)

;; Material ownership history
(define-map ownership-history
  { material-id: uint, sequence: uint }
  {
    previous-owner: principal,
    new-owner: principal,
    transfer-time: uint,
    transfer-reason: (string-ascii 128)
  }
)

;; QR Code to Material ID mapping
(define-map qr-to-material
  { qr-code: (string-ascii 64) }
  { material-id: uint }
)

;; RFID to Material ID mapping
(define-map rfid-to-material
  { rfid-tag: (string-ascii 32) }
  { material-id: uint }
)

;; Authorized updaters for each material
(define-map authorized-updaters
  { material-id: uint, updater: principal }
  { authorized: bool, permissions: uint }
)

;; Material status sequence counters
(define-map material-sequence-counters
  { material-id: uint }
  { history-sequence: uint, ownership-sequence: uint }
)

;; Environmental impact tracking
(define-map environmental-impact
  { material-id: uint }
  {
    initial-carbon-footprint: uint,
    current-carbon-footprint: uint,
    water-usage: uint,
    energy-consumption: uint,
    recycling-benefit: uint
  }
)

;; Private Functions

;; Check if caller is contract owner
(define-private (is-contract-owner (caller principal))
  (is-eq caller (var-get contract-owner))
)

;; Check if caller is material owner
(define-private (is-material-owner (material-id uint) (caller principal))
  (match (map-get? materials { material-id: material-id })
    material (is-eq (get owner material) caller)
    false
  )
)

;; Check if caller is authorized to update material
(define-private (is-authorized-updater (material-id uint) (caller principal))
  (or
    (is-material-owner material-id caller)
    (is-contract-owner caller)
    (default-to false (get authorized (map-get? authorized-updaters { material-id: material-id, updater: caller })))
  )
)

;; Validate status transition
(define-private (is-valid-status-transition (current-status uint) (new-status uint))
  (or
    ;; Created -> In Transit
    (and (is-eq current-status STATUS-CREATED) (is-eq new-status STATUS-IN-TRANSIT))
    ;; In Transit -> Received
    (and (is-eq current-status STATUS-IN-TRANSIT) (is-eq new-status STATUS-RECEIVED))
    ;; Received -> Processing
    (and (is-eq current-status STATUS-RECEIVED) (is-eq new-status STATUS-PROCESSING))
    ;; Processing -> Ready for Disposal
    (and (is-eq current-status STATUS-PROCESSING) (is-eq new-status STATUS-READY-FOR-DISPOSAL))
    ;; Ready for Disposal -> Disposed/Recycled/Upcycled
    (and (is-eq current-status STATUS-READY-FOR-DISPOSAL) 
         (or (is-eq new-status STATUS-DISPOSED)
             (is-eq new-status STATUS-RECYCLED)
             (is-eq new-status STATUS-UPCYCLED)))
    ;; Allow owner/admin to override
    (is-contract-owner tx-sender)
  )
)

;; Validate material type
(define-private (is-valid-material-type (material-type uint))
  (and (>= material-type TYPE-PLASTIC) (<= material-type TYPE-COMPOSITE))
)

;; Update material sequence counters
(define-private (increment-history-sequence (material-id uint))
  (let (
    (counters (default-to { history-sequence: u0, ownership-sequence: u0 }
                          (map-get? material-sequence-counters { material-id: material-id })))
  )
    (map-set material-sequence-counters
      { material-id: material-id }
      (merge counters { history-sequence: (+ (get history-sequence counters) u1) })
    )
    (get history-sequence counters)
  )
)

;; Public Functions

;; Register a new material
(define-public (register-material
  (material-type uint)
  (weight uint)
  (qr-code (string-ascii 64))
  (rfid-tag (string-ascii 32))
  (location (string-ascii 128))
  (description (string-ascii 256))
  (expiry-date (optional uint))
  (carbon-footprint uint)
  (recyclable bool)
  (hazardous bool)
)
  (let (
    (new-material-id (+ (var-get material-counter) u1))
    (current-time burn-block-height)
  )
    ;; Validate inputs
    (asserts! (is-valid-material-type material-type) ERR-INVALID-MATERIAL-TYPE)
    (asserts! (> weight u0) ERR-INVALID-STATUS)
    (asserts! (is-none (map-get? qr-to-material { qr-code: qr-code })) ERR-ALREADY-EXISTS)
    (asserts! (is-none (map-get? rfid-to-material { rfid-tag: rfid-tag })) ERR-ALREADY-EXISTS)
    
    ;; Create material record
    (map-set materials
      { material-id: new-material-id }
      {
        owner: tx-sender,
        creator: tx-sender,
        material-type: material-type,
        weight: weight,
        status: STATUS-CREATED,
        qr-code: qr-code,
        rfid-tag: rfid-tag,
        creation-time: current-time,
        last-updated: current-time,
        location: location,
        description: description,
        expiry-date: expiry-date,
        carbon-footprint: carbon-footprint,
        recyclable: recyclable,
        hazardous: hazardous
      }
    )
    
    ;; Create QR and RFID mappings
    (map-set qr-to-material { qr-code: qr-code } { material-id: new-material-id })
    (map-set rfid-to-material { rfid-tag: rfid-tag } { material-id: new-material-id })
    
    ;; Initialize sequence counters
    (map-set material-sequence-counters
      { material-id: new-material-id }
      { history-sequence: u0, ownership-sequence: u0 }
    )
    
    ;; Initialize environmental impact
    (map-set environmental-impact
      { material-id: new-material-id }
      {
        initial-carbon-footprint: carbon-footprint,
        current-carbon-footprint: carbon-footprint,
        water-usage: u0,
        energy-consumption: u0,
        recycling-benefit: u0
      }
    )
    
    ;; Record initial status in history
    (map-set material-history
      { material-id: new-material-id, sequence: u0 }
      {
        status: STATUS-CREATED,
        timestamp: current-time,
        location: location,
        updated-by: tx-sender,
        notes: "Material created and registered"
      }
    )
    
    ;; Update counter
    (var-set material-counter new-material-id)
    
    (ok new-material-id)
  )
)

;; Update material status
(define-public (update-material-status
  (material-id uint)
  (new-status uint)
  (location (string-ascii 128))
  (notes (string-ascii 256))
)
  (let (
    (material (unwrap! (map-get? materials { material-id: material-id }) ERR-MATERIAL-NOT-FOUND))
    (current-time burn-block-height)
    (sequence (increment-history-sequence material-id))
  )
    ;; Validate authorization
    (asserts! (is-authorized-updater material-id tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Validate status transition
    (asserts! (is-valid-status-transition (get status material) new-status) ERR-INVALID-TRANSITION)
    
    ;; Update material
    (map-set materials
      { material-id: material-id }
      (merge material {
        status: new-status,
        last-updated: current-time,
        location: location
      })
    )
    
    ;; Record in history
    (map-set material-history
      { material-id: material-id, sequence: sequence }
      {
        status: new-status,
        timestamp: current-time,
        location: location,
        updated-by: tx-sender,
        notes: notes
      }
    )
    
    (ok true)
  )
)

;; Transfer material ownership
(define-public (transfer-ownership
  (material-id uint)
  (new-owner principal)
  (reason (string-ascii 128))
)
  (let (
    (material (unwrap! (map-get? materials { material-id: material-id }) ERR-MATERIAL-NOT-FOUND))
    (current-time burn-block-height)
    (counters (default-to { history-sequence: u0, ownership-sequence: u0 }
                          (map-get? material-sequence-counters { material-id: material-id })))
    (new-ownership-sequence (+ (get ownership-sequence counters) u1))
  )
    ;; Validate authorization
    (asserts! (is-material-owner material-id tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Update material ownership
    (map-set materials
      { material-id: material-id }
      (merge material {
        owner: new-owner,
        last-updated: current-time
      })
    )
    
    ;; Record ownership transfer
    (map-set ownership-history
      { material-id: material-id, sequence: new-ownership-sequence }
      {
        previous-owner: (get owner material),
        new-owner: new-owner,
        transfer-time: current-time,
        transfer-reason: reason
      }
    )
    
    ;; Update sequence counter
    (map-set material-sequence-counters
      { material-id: material-id }
      (merge counters { ownership-sequence: new-ownership-sequence })
    )
    
    (ok true)
  )
)

;; Read Functions

;; Get material by ID
(define-read-only (get-material (material-id uint))
  (map-get? materials { material-id: material-id })
)

;; Get material by QR code
(define-read-only (get-material-by-qr (qr-code (string-ascii 64)))
  (match (map-get? qr-to-material { qr-code: qr-code })
    mapping (get-material (get material-id mapping))
    none
  )
)

;; Get material by RFID
(define-read-only (get-material-by-rfid (rfid-tag (string-ascii 32)))
  (match (map-get? rfid-to-material { rfid-tag: rfid-tag })
    mapping (get-material (get material-id mapping))
    none
  )
)

;; Get material history entry
(define-read-only (get-material-history (material-id uint) (sequence uint))
  (map-get? material-history { material-id: material-id, sequence: sequence })
)

;; Get ownership history entry
(define-read-only (get-ownership-history (material-id uint) (sequence uint))
  (map-get? ownership-history { material-id: material-id, sequence: sequence })
)

;; Get environmental impact
(define-read-only (get-environmental-impact (material-id uint))
  (map-get? environmental-impact { material-id: material-id })
)

;; Get current material counter
(define-read-only (get-material-counter)
  (var-get material-counter)
)

;; Administrative Functions

;; Authorize updater for a material
(define-public (authorize-updater
  (material-id uint)
  (updater principal)
  (permissions uint)
)
  (begin
    (asserts! (is-material-owner material-id tx-sender) ERR-NOT-AUTHORIZED)
    (map-set authorized-updaters
      { material-id: material-id, updater: updater }
      { authorized: true, permissions: permissions }
    )
    (ok true)
  )
)

;; Revoke updater authorization
(define-public (revoke-updater (material-id uint) (updater principal))
  (begin
    (asserts! (is-material-owner material-id tx-sender) ERR-NOT-AUTHORIZED)
    (map-delete authorized-updaters { material-id: material-id, updater: updater })
    (ok true)
  )
)

