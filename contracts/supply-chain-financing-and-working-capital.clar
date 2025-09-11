;; Supply Chain Financing and Working Capital Smart Contract
;; Provides financing solutions for supply chain participants

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u400))
(define-constant ERR_FINANCING_NOT_FOUND (err u401))
(define-constant ERR_INVALID_STATUS (err u402))
(define-constant ERR_INSUFFICIENT_COLLATERAL (err u403))
(define-constant ERR_EXPIRED_TERM (err u404))
(define-constant ERR_INVALID_AMOUNT (err u405))
(define-constant ERR_ALREADY_FINANCED (err u406))

;; Data Variables
(define-data-var contract-admin principal CONTRACT_OWNER)
(define-data-var total-financing-requests uint u0)
(define-data-var base-interest-rate uint u500) ;; 5% in basis points
(define-data-var system-enabled bool true)
(define-data-var total-funds-deployed uint u0)

;; Data Maps
(define-map financing-requests
  uint
  {
    request-id: (string-ascii 20),
    applicant: principal,
    financing-type: (string-ascii 20),
    requested-amount: uint,
    collateral-amount: uint,
    interest-rate: uint,
    term-length: uint,
    status: (string-ascii 15),
    created-at: uint,
    funded-at: (optional uint),
    due-date: (optional uint)
  }
)

(define-map invoice-financing
  uint
  {
    invoice-number: (string-ascii 30),
    invoice-amount: uint,
    debtor: principal,
    invoice-due-date: uint,
    discount-rate: uint,
    advance-amount: uint,
    verified: bool,
    payment-received: bool
  }
)

(define-map purchase-order-financing
  uint
  {
    po-number: (string-ascii 30),
    buyer: principal,
    supplier: principal,
    po-amount: uint,
    goods-description: (string-ascii 200),
    delivery-date: uint,
    financing-percentage: uint,
    milestone-payments: (list 5 uint)
  }
)

(define-map inventory-financing
  uint
  {
    inventory-type: (string-ascii 50),
    inventory-value: uint,
    storage-location: (string-ascii 100),
    warehouse-receipt: (buff 32),
    loan-to-value-ratio: uint,
    insurance-policy: (optional (string-ascii 50)),
    inspection-date: uint
  }
)

(define-map supply-chain-participants
  principal
  {
    company-name: (string-ascii 100),
    business-type: (string-ascii 30),
    credit-rating: (string-ascii 5),
    total-financing-received: uint,
    default-rate: uint,
    verified: bool,
    registration-date: uint
  }
)

(define-map repayment-schedule
  {financing-id: uint, payment-number: uint}
  {
    due-date: uint,
    principal-amount: uint,
    interest-amount: uint,
    paid: bool,
    payment-date: (optional uint),
    late-fee: uint
  }
)

(define-map collateral-assets
  {financing-id: uint, asset-id: uint}
  {
    asset-type: (string-ascii 30),
    asset-value: uint,
    asset-description: (string-ascii 200),
    valuation-date: uint,
    liquidation-value: uint,
    pledged: bool
  }
)

;; Public Functions

;; Register as supply chain participant
(define-public (register-participant
  (company-name (string-ascii 100))
  (business-type (string-ascii 30)))
  (let (
    (participant tx-sender)
  )
    (asserts! (is-none (map-get? supply-chain-participants participant)) ERR_ALREADY_FINANCED)
    
    (map-set supply-chain-participants participant {
      company-name: company-name,
      business-type: business-type,
      credit-rating: "NR",
      total-financing-received: u0,
      default-rate: u0,
      verified: false,
      registration-date: block-height
    })
    
    (ok true)
  )
)

;; Request invoice financing
(define-public (request-invoice-financing
  (invoice-number (string-ascii 30))
  (invoice-amount uint)
  (debtor principal)
  (invoice-due-date uint)
  (requested-advance uint))
  (let (
    (applicant tx-sender)
    (request-id (+ (var-get total-financing-requests) u1))
    (discount-rate (calculate-discount-rate applicant))
    (max-advance (/ (* invoice-amount u80) u100)) ;; 80% max advance
  )
    (asserts! (is-verified-participant applicant) ERR_UNAUTHORIZED)
    (asserts! (<= requested-advance max-advance) ERR_INVALID_AMOUNT)
    (asserts! (> invoice-due-date block-height) ERR_EXPIRED_TERM)
    
    ;; Create financing request
    (map-set financing-requests request-id {
      request-id: "REQ-001",
      applicant: applicant,
      financing-type: "INV",
      requested-amount: requested-advance,
      collateral-amount: invoice-amount,
      interest-rate: discount-rate,
      term-length: (- invoice-due-date block-height),
      status: "PENDING",
      created-at: block-height,
      funded-at: none,
      due-date: none
    })
    
    ;; Store invoice details
    (map-set invoice-financing request-id {
      invoice-number: invoice-number,
      invoice-amount: invoice-amount,
      debtor: debtor,
      invoice-due-date: invoice-due-date,
      discount-rate: discount-rate,
      advance-amount: requested-advance,
      verified: false,
      payment-received: false
    })
    
    (var-set total-financing-requests (+ (var-get total-financing-requests) u1))
    (ok request-id)
  )
)

;; Request purchase order financing
(define-public (request-po-financing
  (po-number (string-ascii 30))
  (buyer principal)
  (po-amount uint)
  (goods-description (string-ascii 200))
  (delivery-date uint)
  (requested-percentage uint))
  (let (
    (supplier tx-sender)
    (request-id (+ (var-get total-financing-requests) u1))
    (max-percentage u70) ;; 70% max financing
  )
    (asserts! (is-verified-participant supplier) ERR_UNAUTHORIZED)
    (asserts! (<= requested-percentage max-percentage) ERR_INVALID_AMOUNT)
    (asserts! (> delivery-date block-height) ERR_EXPIRED_TERM)
    
    (let (
      (financing-amount (/ (* po-amount requested-percentage) u100))
      (interest-rate (calculate-po-interest-rate supplier po-amount))
    )
      ;; Create financing request
      (map-set financing-requests request-id {
        request-id: "REQ-PO",
        applicant: supplier,
        financing-type: "PO",
        requested-amount: financing-amount,
        collateral-amount: po-amount,
        interest-rate: interest-rate,
        term-length: (- delivery-date block-height),
        status: "PENDING",
        created-at: block-height,
        funded-at: none,
        due-date: none
      })
      
      ;; Store PO details
      (map-set purchase-order-financing request-id {
        po-number: po-number,
        buyer: buyer,
        supplier: supplier,
        po-amount: po-amount,
        goods-description: goods-description,
        delivery-date: delivery-date,
        financing-percentage: requested-percentage,
        milestone-payments: (list u0 u0 u0 u0 u0)
      })
      
      (var-set total-financing-requests (+ (var-get total-financing-requests) u1))
      (ok request-id)
    )
  )
)

;; Request inventory financing
(define-public (request-inventory-financing
  (inventory-type (string-ascii 50))
  (inventory-value uint)
  (storage-location (string-ascii 100))
  (warehouse-receipt (buff 32))
  (requested-amount uint))
  (let (
    (applicant tx-sender)
    (request-id (+ (var-get total-financing-requests) u1))
    (max-ltv u60) ;; 60% loan-to-value ratio
    (max-amount (/ (* inventory-value max-ltv) u100))
  )
    (asserts! (is-verified-participant applicant) ERR_UNAUTHORIZED)
    (asserts! (<= requested-amount max-amount) ERR_INSUFFICIENT_COLLATERAL)
    
    (let (
      (interest-rate (calculate-inventory-interest-rate applicant inventory-value))
      (ltv-ratio (/ (* requested-amount u100) inventory-value))
    )
      ;; Create financing request
      (map-set financing-requests request-id {
        request-id: "REQ-INV",
        applicant: applicant,
        financing-type: "INV",
        requested-amount: requested-amount,
        collateral-amount: inventory-value,
        interest-rate: interest-rate,
        term-length: u8760, ;; 1 year default
        status: "PENDING",
        created-at: block-height,
        funded-at: none,
        due-date: none
      })
      
      ;; Store inventory details
      (map-set inventory-financing request-id {
        inventory-type: inventory-type,
        inventory-value: inventory-value,
        storage-location: storage-location,
        warehouse-receipt: warehouse-receipt,
        loan-to-value-ratio: ltv-ratio,
        insurance-policy: none,
        inspection-date: block-height
      })
      
      (var-set total-financing-requests (+ (var-get total-financing-requests) u1))
      (ok request-id)
    )
  )
)

;; Approve and fund financing request
(define-public (approve-financing (request-id uint) (approved bool))
  (let (
    (approver tx-sender)
    (request (unwrap! (map-get? financing-requests request-id) ERR_FINANCING_NOT_FOUND))
  )
    (asserts! (is-eq approver (var-get contract-admin)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status request) "PENDING") ERR_INVALID_STATUS)
    
    (if approved
      (begin
        ;; Update request status
        (map-set financing-requests request-id (merge request {
          status: "APPROVED",
          funded-at: (some block-height),
          due-date: (some (+ block-height (get term-length request)))
        }))
        
        ;; Update participant statistics
        (update-participant-stats (get applicant request) (get requested-amount request))
        
        ;; Create repayment schedule
        (create-repayment-schedule request-id request)
        
        ;; Update total funds deployed
        (var-set total-funds-deployed (+ (var-get total-funds-deployed) (get requested-amount request)))
        
        (ok (get requested-amount request))
      )
      (begin
        (map-set financing-requests request-id (merge request {
          status: "REJECTED"
        }))
        (ok u0)
      )
    )
  )
)

;; Make repayment
(define-public (make-repayment 
  (financing-id uint)
  (payment-number uint)
  (payment-amount uint))
  (let (
    (payer tx-sender)
    (request (unwrap! (map-get? financing-requests financing-id) ERR_FINANCING_NOT_FOUND))
    (payment-key {financing-id: financing-id, payment-number: payment-number})
    (payment-schedule (unwrap! (map-get? repayment-schedule payment-key) ERR_FINANCING_NOT_FOUND))
  )
    (asserts! (is-eq payer (get applicant request)) ERR_UNAUTHORIZED)
    (asserts! (not (get paid payment-schedule)) ERR_INVALID_STATUS)
    
    (let (
      (required-amount (+ (get principal-amount payment-schedule) (get interest-amount payment-schedule)))
      (late-fee (if (> block-height (get due-date payment-schedule))
        (calculate-late-fee required-amount)
        u0
      ))
      (total-due (+ required-amount late-fee))
    )
      (asserts! (>= payment-amount total-due) ERR_INVALID_AMOUNT)
      
      ;; Mark payment as paid
      (map-set repayment-schedule payment-key (merge payment-schedule {
        paid: true,
        payment-date: (some block-height),
        late-fee: late-fee
      }))
      
      ;; Check if all payments are complete
      (if (all-payments-complete financing-id)
        (map-set financing-requests financing-id (merge request {
          status: "COMPLETED"
        }))
        (ok true)
      )
    )
  )
)

;; Liquidate collateral (in case of default)
(define-public (liquidate-collateral (financing-id uint))
  (let (
    (liquidator tx-sender)
    (request (unwrap! (map-get? financing-requests financing-id) ERR_FINANCING_NOT_FOUND))
  )
    (asserts! (is-eq liquidator (var-get contract-admin)) ERR_UNAUTHORIZED)
    (asserts! (is-in-default financing-id) ERR_INVALID_STATUS)
    
    ;; Update request status
    (map-set financing-requests financing-id (merge request {
      status: "LIQUIDATED"
    }))
    
    ;; Process liquidation (simplified)
    (process-liquidation financing-id)
  )
)

;; Update credit rating
(define-public (update-credit-rating 
  (participant principal)
  (new-rating (string-ascii 5)))
  (let (
    (admin tx-sender)
    (participant-data (unwrap! (map-get? supply-chain-participants participant) ERR_FINANCING_NOT_FOUND))
  )
    (asserts! (is-eq admin (var-get contract-admin)) ERR_UNAUTHORIZED)
    
    (map-set supply-chain-participants participant (merge participant-data {
      credit-rating: new-rating
    }))
    
    (ok true)
  )
)

;; Verify participant
(define-public (verify-participant (participant principal))
  (let (
    (admin tx-sender)
    (participant-data (unwrap! (map-get? supply-chain-participants participant) ERR_FINANCING_NOT_FOUND))
  )
    (asserts! (is-eq admin (var-get contract-admin)) ERR_UNAUTHORIZED)
    
    (map-set supply-chain-participants participant (merge participant-data {
      verified: true
    }))
    
    (ok true)
  )
)

;; Private Functions

;; Check if participant is verified
(define-private (is-verified-participant (participant principal))
  (match (map-get? supply-chain-participants participant)
    participant-data (get verified participant-data)
    false
  )
)

;; Calculate discount rate for invoice financing
(define-private (calculate-discount-rate (applicant principal))
  (let (
    (participant-data (unwrap-panic (map-get? supply-chain-participants applicant)))
    (base-rate (var-get base-interest-rate))
    (credit-multiplier (get-credit-multiplier (get credit-rating participant-data)))
  )
    (+ base-rate credit-multiplier)
  )
)

;; Calculate interest rate for PO financing
(define-private (calculate-po-interest-rate (supplier principal) (po-amount uint))
  (let (
    (base-rate (var-get base-interest-rate))
    (amount-factor (if (> po-amount u100000) u50 u100)) ;; Lower rate for larger amounts
  )
    (+ base-rate amount-factor)
  )
)

;; Calculate interest rate for inventory financing
(define-private (calculate-inventory-interest-rate (applicant principal) (inventory-value uint))
  (let (
    (base-rate (var-get base-interest-rate))
    (risk-factor u150) ;; Higher risk for inventory
  )
    (+ base-rate risk-factor)
  )
)

;; Get credit multiplier based on rating
(define-private (get-credit-multiplier (rating (string-ascii 5)))
  (if (is-eq rating "AAA") u0
    (if (is-eq rating "AA") u25
      (if (is-eq rating "A") u50
        (if (is-eq rating "BBB") u100
          u200 ;; Default for lower ratings
        )
      )
    )
  )
)

;; Update participant statistics
(define-private (update-participant-stats (participant principal) (amount uint))
  (let (
    (participant-data (unwrap-panic (map-get? supply-chain-participants participant)))
  )
    (map-set supply-chain-participants participant (merge participant-data {
      total-financing-received: (+ (get total-financing-received participant-data) amount)
    }))
  )
)

;; Create repayment schedule
(define-private (create-repayment-schedule 
  (financing-id uint)
  (request {
    request-id: (string-ascii 20),
    applicant: principal,
    financing-type: (string-ascii 20),
    requested-amount: uint,
    collateral-amount: uint,
    interest-rate: uint,
    term-length: uint,
    status: (string-ascii 15),
    created-at: uint,
    funded-at: (optional uint),
    due-date: (optional uint)
  }))
  (let (
    (principal-amount (get requested-amount request))
    (interest-amount (/ (* principal-amount (get interest-rate request)) u10000))
    (due-date (unwrap-panic (get due-date request)))
  )
    ;; Create single payment for simplicity (could be extended for installments)
    (map-set repayment-schedule {financing-id: financing-id, payment-number: u1} {
      due-date: due-date,
      principal-amount: principal-amount,
      interest-amount: interest-amount,
      paid: false,
      payment-date: none,
      late-fee: u0
    })
    
    (ok true)
  )
)

;; Calculate late fee
(define-private (calculate-late-fee (amount uint))
  (/ (* amount u5) u100) ;; 5% late fee
)

;; Check if all payments are complete
(define-private (all-payments-complete (financing-id uint))
  ;; Simplified - check only payment 1
  (let (
    (payment1 (map-get? repayment-schedule {financing-id: financing-id, payment-number: u1}))
  )
    (match payment1
      payment (get paid payment)
      false
    )
  )
)

;; Check if financing is in default
(define-private (is-in-default (financing-id uint))
  (let (
    (payment1 (map-get? repayment-schedule {financing-id: financing-id, payment-number: u1}))
  )
    (match payment1
      payment (and 
        (not (get paid payment))
        (> block-height (+ (get due-date payment) u144)) ;; 1 day grace period
      )
      false
    )
  )
)

;; Process liquidation
(define-private (process-liquidation (financing-id uint))
  ;; Simplified liquidation process
  (ok true)
)

;; Convert int to ASCII
(define-private (int-to-ascii (value uint))
  "REQ-001" ;; Simplified conversion
)

;; Read Only Functions

;; Get financing request details
(define-read-only (get-financing-request (request-id uint))
  (map-get? financing-requests request-id)
)

;; Get invoice financing details
(define-read-only (get-invoice-details (request-id uint))
  (map-get? invoice-financing request-id)
)

;; Get PO financing details
(define-read-only (get-po-details (request-id uint))
  (map-get? purchase-order-financing request-id)
)

;; Get inventory financing details
(define-read-only (get-inventory-details (request-id uint))
  (map-get? inventory-financing request-id)
)

;; Get participant information
(define-read-only (get-participant-info (participant principal))
  (map-get? supply-chain-participants participant)
)

;; Get repayment schedule
(define-read-only (get-payment-schedule 
  (financing-id uint)
  (payment-number uint))
  (map-get? repayment-schedule {financing-id: financing-id, payment-number: payment-number})
)

;; Get total financing requests
(define-read-only (get-total-requests)
  (var-get total-financing-requests)
)

;; Get total funds deployed
(define-read-only (get-total-funds-deployed)
  (var-get total-funds-deployed)
)

;; Get base interest rate
(define-read-only (get-base-rate)
  (var-get base-interest-rate)
)

;; Check if system is enabled
(define-read-only (is-system-enabled)
  (var-get system-enabled)
)

;; Get contract version
(define-read-only (get-contract-version)
  "1.0.0"
)
