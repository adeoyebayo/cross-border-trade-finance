;; Documentary Credit and Guarantee Issuance Smart Contract
;; Manages letters of credit (LC) and bank guarantees for international trade

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u300))
(define-constant ERR_LC_NOT_FOUND (err u301))
(define-constant ERR_INVALID_STATUS (err u302))
(define-constant ERR_EXPIRED_LC (err u303))
(define-constant ERR_INSUFFICIENT_FUNDS (err u304))
(define-constant ERR_INVALID_DOCUMENTS (err u305))
(define-constant ERR_ALREADY_EXISTS (err u306))

;; Data Variables
(define-data-var contract-admin principal CONTRACT_OWNER)
(define-data-var total-lcs uint u0)
(define-data-var system-enabled bool true)
(define-data-var compliance-threshold uint u75)

;; Data Maps
(define-map letters-of-credit
  uint
  {
    lc-number: (string-ascii 20),
    issuing-bank: principal,
    applicant: principal,
    beneficiary: principal,
    amount: uint,
    currency: (string-ascii 3),
    expiry-date: uint,
    status: (string-ascii 15),
    lc-type: (string-ascii 20),
    created-at: uint,
    last-updated: uint
  }
)

(define-map lc-terms-and-conditions
  uint
  {
    payment-terms: (string-ascii 100),
    shipping-terms: (string-ascii 50),
    goods-description: (string-ascii 200),
    required-documents: (list 10 (string-ascii 50)),
    partial-shipment: bool,
    transshipment: bool,
    confirmation-required: bool
  }
)

(define-map bank-guarantees
  uint
  {
    guarantee-number: (string-ascii 20),
    issuing-bank: principal,
    principal-debtor: principal,
    beneficiary: principal,
    amount: uint,
    guarantee-type: (string-ascii 20),
    expiry-date: uint,
    status: (string-ascii 15),
    created-at: uint
  }
)

(define-map trade-documents
  {lc-id: uint, document-type: (string-ascii 30)}
  {
    document-hash: (buff 32),
    submitted-by: principal,
    submission-date: uint,
    verified: bool,
    verifier: (optional principal),
    verification-date: (optional uint)
  }
)

(define-map bank-participants
  principal
  {
    bank-name: (string-ascii 50),
    swift-code: (string-ascii 11),
    country: (string-ascii 3),
    authorized: bool,
    compliance-score: uint,
    total-lcs-issued: uint
  }
)

(define-map lc-amendments
  {lc-id: uint, amendment-id: uint}
  {
    amendment-type: (string-ascii 30),
    original-value: (string-ascii 100),
    new-value: (string-ascii 100),
    requested-by: principal,
    approved-by: (optional principal),
    amendment-date: uint,
    status: (string-ascii 15)
  }
)

;; Public Functions

;; Register a bank as participant
(define-public (register-bank
  (bank-name (string-ascii 50))
  (swift-code (string-ascii 11))
  (country (string-ascii 3)))
  (let (
    (caller tx-sender)
  )
    (asserts! (is-none (map-get? bank-participants caller)) ERR_ALREADY_EXISTS)
    (map-set bank-participants caller {
      bank-name: bank-name,
      swift-code: swift-code,
      country: country,
      authorized: false,
      compliance-score: u0,
      total-lcs-issued: u0
    })
    (ok true)
  )
)

;; Issue a new Letter of Credit
(define-public (issue-letter-of-credit
  (lc-number (string-ascii 20))
  (applicant principal)
  (beneficiary principal)
  (amount uint)
  (currency (string-ascii 3))
  (expiry-date uint)
  (lc-type (string-ascii 20))
  (payment-terms (string-ascii 100))
  (goods-description (string-ascii 200)))
  (let (
    (issuing-bank tx-sender)
    (lc-id (+ (var-get total-lcs) u1))
  )
    (asserts! (is-authorized-bank issuing-bank) ERR_UNAUTHORIZED)
    (asserts! (> expiry-date block-height) ERR_EXPIRED_LC)
    (asserts! (> amount u0) ERR_INSUFFICIENT_FUNDS)
    
    ;; Create LC record
    (map-set letters-of-credit lc-id {
      lc-number: lc-number,
      issuing-bank: issuing-bank,
      applicant: applicant,
      beneficiary: beneficiary,
      amount: amount,
      currency: currency,
      expiry-date: expiry-date,
      status: "ISSUED",
      lc-type: lc-type,
      created-at: block-height,
      last-updated: block-height
    })
    
    ;; Set LC terms
    (map-set lc-terms-and-conditions lc-id {
      payment-terms: payment-terms,
      shipping-terms: "CIF",
      goods-description: goods-description,
      required-documents: (list "BILL_OF_LADING" "INVOICE" "PACKING_LIST"),
      partial-shipment: false,
      transshipment: false,
      confirmation-required: false
    })
    
    ;; Update bank statistics
    (update-bank-lc-count issuing-bank)
    (var-set total-lcs (+ (var-get total-lcs) u1))
    
    (ok lc-id)
  )
)

;; Submit trade documents for LC
(define-public (submit-documents
  (lc-id uint)
  (document-type (string-ascii 30))
  (document-hash (buff 32)))
  (let (
    (submitter tx-sender)
    (lc-record (unwrap! (map-get? letters-of-credit lc-id) ERR_LC_NOT_FOUND))
  )
    (asserts! (is-eq submitter (get beneficiary lc-record)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status lc-record) "ISSUED") ERR_INVALID_STATUS)
    (asserts! (< block-height (get expiry-date lc-record)) ERR_EXPIRED_LC)
    
    ;; Store document
    (map-set trade-documents {lc-id: lc-id, document-type: document-type} {
      document-hash: document-hash,
      submitted-by: submitter,
      submission-date: block-height,
      verified: false,
      verifier: none,
      verification-date: none
    })
    
    ;; Update LC status
    (update-lc-status lc-id "DOC_SUBMITTED")
    
    (ok true)
  )
)

;; Verify submitted documents
(define-public (verify-documents
  (lc-id uint)
  (document-type (string-ascii 30))
  (approved bool))
  (let (
    (verifier tx-sender)
    (lc-record (unwrap! (map-get? letters-of-credit lc-id) ERR_LC_NOT_FOUND))
    (doc-key {lc-id: lc-id, document-type: document-type})
    (doc-record (unwrap! (map-get? trade-documents doc-key) ERR_INVALID_DOCUMENTS))
  )
    (asserts! (or 
      (is-eq verifier (get issuing-bank lc-record))
      (is-eq verifier (var-get contract-admin))
    ) ERR_UNAUTHORIZED)
    
    ;; Update document verification
    (map-set trade-documents doc-key (merge doc-record {
      verified: approved,
      verifier: (some verifier),
      verification-date: (some block-height)
    }))
    
    ;; Check if all required documents are verified
    (if (and approved (all-documents-verified lc-id))
      (update-lc-status lc-id "DOC_VERIFIED")
      (if (not approved)
        (update-lc-status lc-id "DOC_REJECTED")
        (ok true)
      )
    )
  )
)

;; Execute LC payment
(define-public (execute-payment (lc-id uint))
  (let (
    (executor tx-sender)
    (lc-record (unwrap! (map-get? letters-of-credit lc-id) ERR_LC_NOT_FOUND))
  )
    (asserts! (is-eq executor (get issuing-bank lc-record)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status lc-record) "DOC_VERIFIED") ERR_INVALID_STATUS)
    (asserts! (< block-height (get expiry-date lc-record)) ERR_EXPIRED_LC)
    
    ;; Process payment (simplified - in real implementation would involve token transfer)
    (update-lc-status lc-id "PAID")
    
    ;; Create payment audit record
    (create-payment-audit lc-id (get amount lc-record))
    
    (ok (get amount lc-record))
  )
)

;; Issue bank guarantee
(define-public (issue-guarantee
  (guarantee-number (string-ascii 20))
  (principal-debtor principal)
  (beneficiary principal)
  (amount uint)
  (guarantee-type (string-ascii 20))
  (expiry-date uint))
  (let (
    (issuing-bank tx-sender)
    (guarantee-id (+ (var-get total-lcs) u1000)) ;; Offset from LC IDs
  )
    (asserts! (is-authorized-bank issuing-bank) ERR_UNAUTHORIZED)
    (asserts! (> expiry-date block-height) ERR_EXPIRED_LC)
    (asserts! (> amount u0) ERR_INSUFFICIENT_FUNDS)
    
    (map-set bank-guarantees guarantee-id {
      guarantee-number: guarantee-number,
      issuing-bank: issuing-bank,
      principal-debtor: principal-debtor,
      beneficiary: beneficiary,
      amount: amount,
      guarantee-type: guarantee-type,
      expiry-date: expiry-date,
      status: "ACTIVE",
      created-at: block-height
    })
    
    (ok guarantee-id)
  )
)

;; Request LC amendment
(define-public (request-amendment
  (lc-id uint)
  (amendment-type (string-ascii 30))
  (original-value (string-ascii 100))
  (new-value (string-ascii 100)))
  (let (
    (requester tx-sender)
    (lc-record (unwrap! (map-get? letters-of-credit lc-id) ERR_LC_NOT_FOUND))
    (amendment-id (+ lc-id u1000))
  )
    (asserts! (is-eq requester (get applicant lc-record)) ERR_UNAUTHORIZED)
    (asserts! (< block-height (get expiry-date lc-record)) ERR_EXPIRED_LC)
    
    (map-set lc-amendments {lc-id: lc-id, amendment-id: amendment-id} {
      amendment-type: amendment-type,
      original-value: original-value,
      new-value: new-value,
      requested-by: requester,
      approved-by: none,
      amendment-date: block-height,
      status: "PENDING"
    })
    
    (ok amendment-id)
  )
)

;; Approve LC amendment
(define-public (approve-amendment
  (lc-id uint)
  (amendment-id uint)
  (approved bool))
  (let (
    (approver tx-sender)
    (lc-record (unwrap! (map-get? letters-of-credit lc-id) ERR_LC_NOT_FOUND))
    (amendment-key {lc-id: lc-id, amendment-id: amendment-id})
    (amendment-record (unwrap! (map-get? lc-amendments amendment-key) ERR_LC_NOT_FOUND))
  )
    (asserts! (is-eq approver (get issuing-bank lc-record)) ERR_UNAUTHORIZED)
    
    (map-set lc-amendments amendment-key (merge amendment-record {
      approved-by: (some approver),
      status: (if approved "APPROVED" "REJECTED")
    }))
    
    (if approved
      (apply-amendment lc-id amendment-record)
      (ok false)
    )
  )
)

;; Authorize bank
(define-public (authorize-bank (bank principal) (compliance-score uint))
  (let (
    (admin tx-sender)
    (bank-record (unwrap! (map-get? bank-participants bank) ERR_LC_NOT_FOUND))
  )
    (asserts! (is-eq admin (var-get contract-admin)) ERR_UNAUTHORIZED)
    (asserts! (>= compliance-score (var-get compliance-threshold)) ERR_UNAUTHORIZED)
    
    (map-set bank-participants bank (merge bank-record {
      authorized: true,
      compliance-score: compliance-score
    }))
    
    (ok true)
  )
)

;; Private Functions

;; Check if bank is authorized
(define-private (is-authorized-bank (bank principal))
  (match (map-get? bank-participants bank)
    bank-data (get authorized bank-data)
    false
  )
)

;; Update LC status
(define-private (update-lc-status (lc-id uint) (new-status (string-ascii 15)))
  (let (
    (lc-record (unwrap-panic (map-get? letters-of-credit lc-id)))
  )
    (map-set letters-of-credit lc-id (merge lc-record {
      status: new-status,
      last-updated: block-height
    }))
  )
)

;; Update bank LC count
(define-private (update-bank-lc-count (bank principal))
  (let (
    (bank-record (unwrap-panic (map-get? bank-participants bank)))
  )
    (map-set bank-participants bank (merge bank-record {
      total-lcs-issued: (+ (get total-lcs-issued bank-record) u1)
    }))
  )
)

;; Check if all required documents are verified
(define-private (all-documents-verified (lc-id uint))
  ;; Simplified check - in real implementation would check all required documents
  (let (
    (bill-of-lading (map-get? trade-documents {lc-id: lc-id, document-type: "BILL_OF_LADING"}))
    (invoice (map-get? trade-documents {lc-id: lc-id, document-type: "INVOICE"}))
  )
    (and 
      (is-some bill-of-lading)
      (is-some invoice)
      (get verified (unwrap-panic bill-of-lading))
      (get verified (unwrap-panic invoice))
    )
  )
)

;; Create payment audit record
(define-private (create-payment-audit (lc-id uint) (amount uint))
  ;; Simplified audit creation
  (ok true)
)

;; Apply amendment to LC
(define-private (apply-amendment 
  (lc-id uint)
  (amendment {
    amendment-type: (string-ascii 30),
    original-value: (string-ascii 100),
    new-value: (string-ascii 100),
    requested-by: principal,
    approved-by: (optional principal),
    amendment-date: uint,
    status: (string-ascii 15)
  }))
  (let (
    (lc-record (unwrap-panic (map-get? letters-of-credit lc-id)))
  )
    ;; Apply amendment based on type (simplified)
    (if (is-eq (get amendment-type amendment) "AMOUNT")
      (map-set letters-of-credit lc-id (merge lc-record {
        amount: (string-to-uint (get new-value amendment)),
        last-updated: block-height
      }))
      (ok true)
    )
  )
)

;; Convert string to uint (simplified)
(define-private (string-to-uint (str (string-ascii 100)))
  u100000 ;; Simplified conversion
)

;; Read Only Functions

;; Get LC details
(define-read-only (get-lc-details (lc-id uint))
  (map-get? letters-of-credit lc-id)
)

;; Get LC terms and conditions
(define-read-only (get-lc-terms (lc-id uint))
  (map-get? lc-terms-and-conditions lc-id)
)

;; Get bank guarantee details
(define-read-only (get-guarantee-details (guarantee-id uint))
  (map-get? bank-guarantees guarantee-id)
)

;; Get trade document
(define-read-only (get-trade-document 
  (lc-id uint)
  (document-type (string-ascii 30)))
  (map-get? trade-documents {lc-id: lc-id, document-type: document-type})
)

;; Get bank participant info
(define-read-only (get-bank-info (bank principal))
  (map-get? bank-participants bank)
)

;; Get total LCs issued
(define-read-only (get-total-lcs)
  (var-get total-lcs)
)

;; Check if system is enabled
(define-read-only (is-system-enabled)
  (var-get system-enabled)
)

;; Get LC amendment details
(define-read-only (get-amendment-details
  (lc-id uint)
  (amendment-id uint))
  (map-get? lc-amendments {lc-id: lc-id, amendment-id: amendment-id})
)

;; Get contract version
(define-read-only (get-contract-version)
  "1.0.0"
)
