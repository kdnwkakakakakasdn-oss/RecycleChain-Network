;; Recycling Marketplace Contract
;; Platform connecting waste generators with recyclers and upcycling artisans
;; Facilitates transparent trading of recyclable materials with quality verification

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-LISTING-NOT-FOUND (err u201))
(define-constant ERR-INVALID-PRICE (err u202))
(define-constant ERR-INSUFFICIENT-FUNDS (err u203))
(define-constant ERR-ALREADY-SOLD (err u204))
(define-constant ERR-INVALID-QUANTITY (err u205))
(define-constant ERR-SELF-PURCHASE (err u206))
(define-constant ERR-LISTING-EXPIRED (err u207))
(define-constant ERR-INVALID-RATING (err u208))
(define-constant ERR-TRANSACTION-NOT-FOUND (err u209))
(define-constant ERR-ALREADY-RATED (err u210))
(define-constant ERR-INVALID-STATUS (err u211))
(define-constant ERR-INVALID-CATEGORY (err u212))

;; Listing Status Constants
(define-constant STATUS-ACTIVE u0)
(define-constant STATUS-SOLD u1)
(define-constant STATUS-EXPIRED u2)
(define-constant STATUS-CANCELLED u3)
(define-constant STATUS-RESERVED u4)

;; Material Categories
(define-constant CATEGORY-PLASTIC u1)
(define-constant CATEGORY-METAL u2)
(define-constant CATEGORY-GLASS u3)
(define-constant CATEGORY-PAPER u4)
(define-constant CATEGORY-ELECTRONIC u5)
(define-constant CATEGORY-ORGANIC u6)
(define-constant CATEGORY-TEXTILE u7)
(define-constant CATEGORY-COMPOSITE u8)

;; Quality Grades
(define-constant QUALITY-EXCELLENT u5)
(define-constant QUALITY-GOOD u4)
(define-constant QUALITY-FAIR u3)
(define-constant QUALITY-POOR u2)
(define-constant QUALITY-DAMAGED u1)

;; Transaction Status
(define-constant TX-STATUS-PENDING u0)
(define-constant TX-STATUS-CONFIRMED u1)
(define-constant TX-STATUS-COMPLETED u2)
(define-constant TX-STATUS-DISPUTED u3)
(define-constant TX-STATUS-CANCELLED u4)

;; Contract Owner and Marketplace Fee (in basis points, e.g., 250 = 2.5%)
(define-data-var contract-owner principal tx-sender)
(define-data-var marketplace-fee uint u250)
(define-data-var minimum-listing-duration uint u144) ;; ~24 hours in blocks

;; Counters
(define-data-var listing-counter uint u0)
(define-data-var transaction-counter uint u0)

;; Data Maps

;; Core listing information
(define-map listings
  { listing-id: uint }
  {
    seller: principal,
    material-category: uint,
    material-type: (string-ascii 64),
    quantity: uint,
    unit: (string-ascii 16),
    price-per-unit: uint,
    total-price: uint,
    quality-grade: uint,
    location: (string-ascii 128),
    description: (string-ascii 512),
    images: (list 5 (string-ascii 256)),
    certifications: (list 3 (string-ascii 128)),
    status: uint,
    created-at: uint,
    expires-at: uint,
    last-updated: uint,
    reserved-by: (optional principal),
    reserved-until: (optional uint)
  }
)

;; Marketplace transactions
(define-map transactions
  { transaction-id: uint }
  {
    listing-id: uint,
    buyer: principal,
    seller: principal,
    quantity: uint,
    unit-price: uint,
    total-amount: uint,
    marketplace-fee-amount: uint,
    status: uint,
    created-at: uint,
    confirmed-at: (optional uint),
    completed-at: (optional uint),
    delivery-address: (string-ascii 256),
    delivery-notes: (string-ascii 256),
    tracking-info: (optional (string-ascii 128))
  }
)

;; User ratings and reviews
(define-map user-ratings
  { transaction-id: uint, rater: principal }
  {
    rating: uint,
    review: (string-ascii 512),
    rated-user: principal,
    created-at: uint
  }
)

;; User reputation scores
(define-map user-reputation
  { user: principal }
  {
    total-transactions: uint,
    successful-transactions: uint,
    total-rating-points: uint,
    rating-count: uint,
    average-rating: uint,
    last-updated: uint
  }
)

;; Seller profiles
(define-map seller-profiles
  { seller: principal }
  {
    business-name: (string-ascii 128),
    description: (string-ascii 512),
    location: (string-ascii 128),
    contact-info: (string-ascii 256),
    certifications: (list 5 (string-ascii 128)),
    specializations: (list 10 (string-ascii 64)),
    verified: bool,
    created-at: uint
  }
)

;; Buyer profiles
(define-map buyer-profiles
  { buyer: principal }
  {
    company-name: (string-ascii 128),
    industry-type: (string-ascii 64),
    preferred-materials: (list 10 uint),
    location: (string-ascii 128),
    contact-info: (string-ascii 256),
    verified: bool,
    created-at: uint
  }
)

;; Material watchlist for buyers
(define-map watchlist
  { buyer: principal, listing-id: uint }
  { added-at: uint, notifications-enabled: bool }
)

;; Dispute cases
(define-map disputes
  { transaction-id: uint }
  {
    initiated-by: principal,
    reason: (string-ascii 256),
    status: uint,
    created-at: uint,
    resolved-at: (optional uint),
    resolution: (optional (string-ascii 512))
  }
)

;; Private Functions

;; Check if caller is contract owner
(define-private (is-contract-owner (caller principal))
  (is-eq caller (var-get contract-owner))
)

;; Check if caller is listing owner
(define-private (is-listing-owner (listing-id uint) (caller principal))
  (match (map-get? listings { listing-id: listing-id })
    listing (is-eq (get seller listing) caller)
    false
  )
)

;; Validate material category
(define-private (is-valid-category (category uint))
  (and (>= category CATEGORY-PLASTIC) (<= category CATEGORY-COMPOSITE))
)

;; Validate quality grade
(define-private (is-valid-quality (quality uint))
  (and (>= quality QUALITY-DAMAGED) (<= quality QUALITY-EXCELLENT))
)

;; Calculate marketplace fee
(define-private (calculate-fee (amount uint))
  (/ (* amount (var-get marketplace-fee)) u10000)
)

;; Check if listing is active and not expired
(define-private (is-listing-available (listing-id uint))
  (match (map-get? listings { listing-id: listing-id })
    listing
      (let (
        (current-time burn-block-height)
      )
        (and
          (is-eq (get status listing) STATUS-ACTIVE)
          (> (get expires-at listing) current-time)
          (is-none (get reserved-by listing))
        )
      )
    false
  )
)

;; Update user reputation after transaction
(define-private (update-user-reputation (user principal) (success bool))
  (let (
    (current-rep (default-to {
      total-transactions: u0,
      successful-transactions: u0,
      total-rating-points: u0,
      rating-count: u0,
      average-rating: u0,
      last-updated: u0
    } (map-get? user-reputation { user: user })))
    (new-total (+ (get total-transactions current-rep) u1))
    (new-successful (if success (+ (get successful-transactions current-rep) u1) 
                                (get successful-transactions current-rep)))
    (current-time burn-block-height)
  )
    (map-set user-reputation
      { user: user }
      (merge current-rep {
        total-transactions: new-total,
        successful-transactions: new-successful,
        last-updated: current-time
      })
    )
  )
)

;; Public Functions

;; Create seller profile
(define-public (create-seller-profile
  (business-name (string-ascii 128))
  (description (string-ascii 512))
  (location (string-ascii 128))
  (contact-info (string-ascii 256))
  (certifications (list 5 (string-ascii 128)))
  (specializations (list 10 (string-ascii 64)))
)
  (let (
    (current-time burn-block-height)
  )
    (map-set seller-profiles
      { seller: tx-sender }
      {
        business-name: business-name,
        description: description,
        location: location,
        contact-info: contact-info,
        certifications: certifications,
        specializations: specializations,
        verified: false,
        created-at: current-time
      }
    )
    (ok true)
  )
)

;; Create buyer profile
(define-public (create-buyer-profile
  (company-name (string-ascii 128))
  (industry-type (string-ascii 64))
  (preferred-materials (list 10 uint))
  (location (string-ascii 128))
  (contact-info (string-ascii 256))
)
  (let (
    (current-time burn-block-height)
  )
    (map-set buyer-profiles
      { buyer: tx-sender }
      {
        company-name: company-name,
        industry-type: industry-type,
        preferred-materials: preferred-materials,
        location: location,
        contact-info: contact-info,
        verified: false,
        created-at: current-time
      }
    )
    (ok true)
  )
)

;; Create a new material listing
(define-public (create-listing
  (material-category uint)
  (material-type (string-ascii 64))
  (quantity uint)
  (unit (string-ascii 16))
  (price-per-unit uint)
  (quality-grade uint)
  (location (string-ascii 128))
  (description (string-ascii 512))
  (images (list 5 (string-ascii 256)))
  (certifications (list 3 (string-ascii 128)))
  (duration-blocks uint)
)
  (let (
    (new-listing-id (+ (var-get listing-counter) u1))
    (current-time burn-block-height)
    (total-price (* quantity price-per-unit))
    (expires-at (+ current-time duration-blocks))
  )
    ;; Validate inputs
    (asserts! (is-valid-category material-category) ERR-INVALID-CATEGORY)
    (asserts! (is-valid-quality quality-grade) ERR-INVALID-RATING)
    (asserts! (> quantity u0) ERR-INVALID-QUANTITY)
    (asserts! (> price-per-unit u0) ERR-INVALID-PRICE)
    (asserts! (>= duration-blocks (var-get minimum-listing-duration)) ERR-INVALID-STATUS)
    
    ;; Create listing
    (map-set listings
      { listing-id: new-listing-id }
      {
        seller: tx-sender,
        material-category: material-category,
        material-type: material-type,
        quantity: quantity,
        unit: unit,
        price-per-unit: price-per-unit,
        total-price: total-price,
        quality-grade: quality-grade,
        location: location,
        description: description,
        images: images,
        certifications: certifications,
        status: STATUS-ACTIVE,
        created-at: current-time,
        expires-at: expires-at,
        last-updated: current-time,
        reserved-by: none,
        reserved-until: none
      }
    )
    
    ;; Update counter
    (var-set listing-counter new-listing-id)
    
    (ok new-listing-id)
  )
)

;; Purchase materials from a listing
(define-public (purchase-listing
  (listing-id uint)
  (quantity uint)
  (delivery-address (string-ascii 256))
  (delivery-notes (string-ascii 256))
)
  (let (
    (listing (unwrap! (map-get? listings { listing-id: listing-id }) ERR-LISTING-NOT-FOUND))
    (new-transaction-id (+ (var-get transaction-counter) u1))
    (current-time burn-block-height)
    (unit-price (get price-per-unit listing))
    (total-amount (* quantity unit-price))
    (fee-amount (calculate-fee total-amount))
  )
    ;; Validate purchase
    (asserts! (is-listing-available listing-id) ERR-LISTING-EXPIRED)
    (asserts! (not (is-eq tx-sender (get seller listing))) ERR-SELF-PURCHASE)
    (asserts! (> quantity u0) ERR-INVALID-QUANTITY)
    (asserts! (<= quantity (get quantity listing)) ERR-INVALID-QUANTITY)
    
    ;; Create transaction record
    (map-set transactions
      { transaction-id: new-transaction-id }
      {
        listing-id: listing-id,
        buyer: tx-sender,
        seller: (get seller listing),
        quantity: quantity,
        unit-price: unit-price,
        total-amount: total-amount,
        marketplace-fee-amount: fee-amount,
        status: TX-STATUS-PENDING,
        created-at: current-time,
        confirmed-at: none,
        completed-at: none,
        delivery-address: delivery-address,
        delivery-notes: delivery-notes,
        tracking-info: none
      }
    )
    
    ;; Update listing status if fully purchased
    (if (is-eq quantity (get quantity listing))
      (map-set listings
        { listing-id: listing-id }
        (merge listing {
          status: STATUS-SOLD,
          last-updated: current-time
        })
      )
      ;; Reduce available quantity
      (map-set listings
        { listing-id: listing-id }
        (merge listing {
          quantity: (- (get quantity listing) quantity),
          total-price: (* (- (get quantity listing) quantity) unit-price),
          last-updated: current-time
        })
      )
    )
    
    ;; Update counter
    (var-set transaction-counter new-transaction-id)
    
    (ok new-transaction-id)
  )
)

;; Confirm transaction (by seller)
(define-public (confirm-transaction (transaction-id uint))
  (let (
    (transaction (unwrap! (map-get? transactions { transaction-id: transaction-id }) ERR-TRANSACTION-NOT-FOUND))
    (current-time burn-block-height)
  )
    ;; Validate authorization and status
    (asserts! (is-eq tx-sender (get seller transaction)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status transaction) TX-STATUS-PENDING) ERR-INVALID-STATUS)
    
    ;; Update transaction
    (map-set transactions
      { transaction-id: transaction-id }
      (merge transaction {
        status: TX-STATUS-CONFIRMED,
        confirmed-at: (some current-time)
      })
    )
    
    ;; Update user reputations
    (update-user-reputation (get buyer transaction) true)
    (update-user-reputation (get seller transaction) true)
    
    (ok true)
  )
)

;; Complete transaction (by buyer)
(define-public (complete-transaction (transaction-id uint))
  (let (
    (transaction (unwrap! (map-get? transactions { transaction-id: transaction-id }) ERR-TRANSACTION-NOT-FOUND))
    (current-time burn-block-height)
  )
    ;; Validate authorization and status
    (asserts! (is-eq tx-sender (get buyer transaction)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status transaction) TX-STATUS-CONFIRMED) ERR-INVALID-STATUS)
    
    ;; Update transaction
    (map-set transactions
      { transaction-id: transaction-id }
      (merge transaction {
        status: TX-STATUS-COMPLETED,
        completed-at: (some current-time)
      })
    )
    
    (ok true)
  )
)

;; Rate and review a user after transaction
(define-public (rate-user
  (transaction-id uint)
  (rating uint)
  (review (string-ascii 512))
  (rated-user principal)
)
  (let (
    (transaction (unwrap! (map-get? transactions { transaction-id: transaction-id }) ERR-TRANSACTION-NOT-FOUND))
    (current-time burn-block-height)
    (current-rep (default-to {
      total-transactions: u0,
      successful-transactions: u0,
      total-rating-points: u0,
      rating-count: u0,
      average-rating: u0,
      last-updated: u0
    } (map-get? user-reputation { user: rated-user })))
  )
    ;; Validate rating and transaction
    (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-RATING)
    (asserts! (is-eq (get status transaction) TX-STATUS-COMPLETED) ERR-INVALID-STATUS)
    (asserts! (or (is-eq tx-sender (get buyer transaction)) 
                  (is-eq tx-sender (get seller transaction))) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq rated-user (get buyer transaction))
                  (is-eq rated-user (get seller transaction))) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq tx-sender rated-user)) ERR-INVALID-STATUS)
    (asserts! (is-none (map-get? user-ratings { transaction-id: transaction-id, rater: tx-sender })) ERR-ALREADY-RATED)
    
    ;; Create rating record
    (map-set user-ratings
      { transaction-id: transaction-id, rater: tx-sender }
      {
        rating: rating,
        review: review,
        rated-user: rated-user,
        created-at: current-time
      }
    )
    
    ;; Update user reputation
    (let (
      (new-total-points (+ (get total-rating-points current-rep) rating))
      (new-rating-count (+ (get rating-count current-rep) u1))
      (new-average-rating (/ new-total-points new-rating-count))
    )
      (map-set user-reputation
        { user: rated-user }
        (merge current-rep {
          total-rating-points: new-total-points,
          rating-count: new-rating-count,
          average-rating: new-average-rating,
          last-updated: current-time
        })
      )
    )
    
    (ok true)
  )
)

;; Read Functions

;; Get listing by ID
(define-read-only (get-listing (listing-id uint))
  (map-get? listings { listing-id: listing-id })
)

;; Get transaction by ID
(define-read-only (get-transaction (transaction-id uint))
  (map-get? transactions { transaction-id: transaction-id })
)

;; Get seller profile
(define-read-only (get-seller-profile (seller principal))
  (map-get? seller-profiles { seller: seller })
)

;; Get buyer profile
(define-read-only (get-buyer-profile (buyer principal))
  (map-get? buyer-profiles { buyer: buyer })
)

;; Get user reputation
(define-read-only (get-user-reputation (user principal))
  (map-get? user-reputation { user: user })
)

;; Get user rating for specific transaction
(define-read-only (get-user-rating (transaction-id uint) (rater principal))
  (map-get? user-ratings { transaction-id: transaction-id, rater: rater })
)

;; Get current counters
(define-read-only (get-listing-counter)
  (var-get listing-counter)
)

(define-read-only (get-transaction-counter)
  (var-get transaction-counter)
)

;; Administrative Functions

;; Update marketplace fee (owner only)
(define-public (update-marketplace-fee (new-fee uint))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-fee u1000) ERR-INVALID-PRICE) ;; Max 10%
    (var-set marketplace-fee new-fee)
    (ok true)
  )
)

;; Verify seller or buyer (owner only)
(define-public (verify-seller (seller principal))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? seller-profiles { seller: seller })
      profile
        (begin
          (map-set seller-profiles
            { seller: seller }
            (merge profile { verified: true })
          )
          (ok true)
        )
      ERR-NOT-AUTHORIZED
    )
  )
)

(define-public (verify-buyer (buyer principal))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (match (map-get? buyer-profiles { buyer: buyer })
      profile
        (begin
          (map-set buyer-profiles
            { buyer: buyer }
            (merge profile { verified: true })
          )
          (ok true)
        )
      ERR-NOT-AUTHORIZED
    )
  )
)

