;; Invoice Factoring Marketplace Contract
;; Manages invoice factoring, risk assessment, and payment collections

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-invoice (err u103))
(define-constant err-already-factored (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-invoice-expired (err u106))
(define-constant err-payment-overdue (err u107))
(define-constant err-already-paid (err u108))

;; Data Variables
(define-data-var invoice-counter uint u0)
(define-data-var transaction-counter uint u0)

;; Data Maps
(define-map invoices
  { invoice-id: uint }
  {
    business: principal,
    debtor: principal,
    invoice-amount: uint,
    factored-amount: uint,
    issue-date: uint,
    due-date: uint,
    status: (string-ascii 20),
    risk-score: uint,
    verified: bool,
    invoice-hash: (buff 32)
  }
)

(define-map factoring-transactions
  { transaction-id: uint }
  {
    invoice-id: uint,
    investor: principal,
    business: principal,
    purchase-amount: uint,
    discount-rate: uint,
    transaction-date: uint,
    maturity-date: uint,
    status: (string-ascii 20)
  }
)

(define-map business-profiles
  { business: principal }
  {
    registered: bool,
    total-invoices: uint,
    total-factored: uint,
    credit-score: uint,
    default-count: uint
  }
)

(define-map investor-profiles
  { investor: principal }
  {
    registered: bool,
    total-invested: uint,
    active-investments: uint,
    returns-earned: uint
  }
)

(define-map payment-collections
  { invoice-id: uint }
  {
    amount-collected: uint,
    collection-date: uint,
    paid-to-investor: bool,
    collector: principal
  }
)

(define-map risk-assessments
  { invoice-id: uint }
  {
    payment-history-score: uint,
    amount-risk-score: uint,
    debtor-creditworthiness: uint,
    overall-risk: uint,
    assessed-by: principal,
    assessed-at: uint
  }
)

(define-map market-listings
  { invoice-id: uint }
  {
    listed: bool,
    asking-price: uint,
    discount-percentage: uint,
    min-investment: uint
  }
)

;; Read-only functions
(define-read-only (get-invoice (invoice-id uint))
  (ok (map-get? invoices { invoice-id: invoice-id }))
)

(define-read-only (get-transaction (transaction-id uint))
  (ok (map-get? factoring-transactions { transaction-id: transaction-id }))
)

(define-read-only (get-business-profile (business principal))
  (ok (map-get? business-profiles { business: business }))
)

(define-read-only (get-investor-profile (investor principal))
  (ok (map-get? investor-profiles { investor: investor }))
)

(define-read-only (get-risk-assessment (invoice-id uint))
  (ok (map-get? risk-assessments { invoice-id: invoice-id }))
)

(define-read-only (is-invoice-available (invoice-id uint))
  (match (map-get? invoices { invoice-id: invoice-id })
    invoice (ok (is-eq (get status invoice) "pending"))
    (ok false)
  )
)

(define-read-only (get-invoice-counter)
  (ok (var-get invoice-counter))
)

;; Business registration
(define-public (register-business)
  (begin
    (asserts! (is-none (map-get? business-profiles { business: tx-sender })) err-unauthorized)
    
    (map-set business-profiles
      { business: tx-sender }
      {
        registered: true,
        total-invoices: u0,
        total-factored: u0,
        credit-score: u500,
        default-count: u0
      }
    )
    
    (ok true)
  )
)

;; Investor registration
(define-public (register-investor)
  (begin
    (asserts! (is-none (map-get? investor-profiles { investor: tx-sender })) err-unauthorized)
    
    (map-set investor-profiles
      { investor: tx-sender }
      {
        registered: true,
        total-invested: u0,
        active-investments: u0,
        returns-earned: u0
      }
    )
    
    (ok true)
  )
)

;; Submit invoice for factoring
(define-public (submit-invoice
  (debtor principal)
  (invoice-amount uint)
  (due-date uint)
  (invoice-hash (buff 32))
)
  (let
    (
      (invoice-id (+ (var-get invoice-counter) u1))
      (business-profile (unwrap! (map-get? business-profiles { business: tx-sender }) err-unauthorized))
    )
    (asserts! (get registered business-profile) err-unauthorized)
    (asserts! (> invoice-amount u0) err-invalid-invoice)
    (asserts! (> due-date block-height) err-invalid-invoice)
    
    (map-set invoices
      { invoice-id: invoice-id }
      {
        business: tx-sender,
        debtor: debtor,
        invoice-amount: invoice-amount,
        factored-amount: u0,
        issue-date: block-height,
        due-date: due-date,
        status: "pending",
        risk-score: u50,
        verified: false,
        invoice-hash: invoice-hash
      }
    )
    
    (map-set business-profiles
      { business: tx-sender }
      (merge business-profile { total-invoices: (+ (get total-invoices business-profile) u1) })
    )
    
    (var-set invoice-counter invoice-id)
    (ok invoice-id)
  )
)

;; Assess invoice risk
(define-public (assess-risk
  (invoice-id uint)
  (payment-history-score uint)
  (amount-risk-score uint)
  (debtor-creditworthiness uint)
)
  (let
    (
      (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
      (overall-risk (/ (+ payment-history-score amount-risk-score debtor-creditworthiness) u3))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set risk-assessments
      { invoice-id: invoice-id }
      {
        payment-history-score: payment-history-score,
        amount-risk-score: amount-risk-score,
        debtor-creditworthiness: debtor-creditworthiness,
        overall-risk: overall-risk,
        assessed-by: tx-sender,
        assessed-at: block-height
      }
    )
    
    (map-set invoices
      { invoice-id: invoice-id }
      (merge invoice { risk-score: overall-risk, verified: true })
    )
    
    (ok true)
  )
)

;; List invoice for factoring
(define-public (list-invoice
  (invoice-id uint)
  (discount-percentage uint)
  (min-investment uint)
)
  (let
    (
      (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
      (asking-price (- (get invoice-amount invoice) (/ (* (get invoice-amount invoice) discount-percentage) u100)))
    )
    (asserts! (is-eq (get business invoice) tx-sender) err-unauthorized)
    (asserts! (get verified invoice) err-invalid-invoice)
    (asserts! (is-eq (get status invoice) "pending") err-already-factored)
    
    (map-set market-listings
      { invoice-id: invoice-id }
      {
        listed: true,
        asking-price: asking-price,
        discount-percentage: discount-percentage,
        min-investment: min-investment
      }
    )
    
    (ok true)
  )
)

;; Purchase invoice (factoring)
(define-public (purchase-invoice (invoice-id uint))
  (let
    (
      (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
      (listing (unwrap! (map-get? market-listings { invoice-id: invoice-id }) err-not-found))
      (investor-profile (unwrap! (map-get? investor-profiles { investor: tx-sender }) err-unauthorized))
      (business-profile (unwrap! (map-get? business-profiles { business: (get business invoice) }) err-not-found))
      (transaction-id (+ (var-get transaction-counter) u1))
    )
    (asserts! (get registered investor-profile) err-unauthorized)
    (asserts! (get listed listing) err-not-found)
    (asserts! (is-eq (get status invoice) "pending") err-already-factored)
    
    ;; Record transaction
    (map-set factoring-transactions
      { transaction-id: transaction-id }
      {
        invoice-id: invoice-id,
        investor: tx-sender,
        business: (get business invoice),
        purchase-amount: (get asking-price listing),
        discount-rate: (get discount-percentage listing),
        transaction-date: block-height,
        maturity-date: (get due-date invoice),
        status: "active"
      }
    )
    
    ;; Update invoice status
    (map-set invoices
      { invoice-id: invoice-id }
      (merge invoice { 
        status: "factored",
        factored-amount: (get asking-price listing)
      })
    )
    
    ;; Update profiles
    (map-set investor-profiles
      { investor: tx-sender }
      (merge investor-profile {
        total-invested: (+ (get total-invested investor-profile) (get asking-price listing)),
        active-investments: (+ (get active-investments investor-profile) u1)
      })
    )
    
    (map-set business-profiles
      { business: (get business invoice) }
      (merge business-profile {
        total-factored: (+ (get total-factored business-profile) (get asking-price listing))
      })
    )
    
    (var-set transaction-counter transaction-id)
    (ok transaction-id)
  )
)

;; Record payment collection
(define-public (record-payment (invoice-id uint) (amount uint))
  (let
    (
      (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get debtor invoice))) err-unauthorized)
    (asserts! (is-eq (get status invoice) "factored") err-invalid-invoice)
    
    (map-set payment-collections
      { invoice-id: invoice-id }
      {
        amount-collected: amount,
        collection-date: block-height,
        paid-to-investor: false,
        collector: tx-sender
      }
    )
    
    (map-set invoices
      { invoice-id: invoice-id }
      (merge invoice { status: "collected" })
    )
    
    (ok true)
  )
)

;; Distribute payment to investor
(define-public (distribute-payment (invoice-id uint) (transaction-id uint))
  (let
    (
      (transaction (unwrap! (map-get? factoring-transactions { transaction-id: transaction-id }) err-not-found))
      (collection (unwrap! (map-get? payment-collections { invoice-id: invoice-id }) err-not-found))
      (investor-profile (unwrap! (map-get? investor-profiles { investor: (get investor transaction) }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (get paid-to-investor collection)) err-already-paid)
    
    (map-set payment-collections
      { invoice-id: invoice-id }
      (merge collection { paid-to-investor: true })
    )
    
    (map-set factoring-transactions
      { transaction-id: transaction-id }
      (merge transaction { status: "completed" })
    )
    
    (map-set investor-profiles
      { investor: (get investor transaction) }
      (merge investor-profile {
        active-investments: (- (get active-investments investor-profile) u1),
        returns-earned: (+ (get returns-earned investor-profile) (get amount-collected collection))
      })
    )
    
    (ok true)
  )
)

;; Initialize
(begin
  (var-set invoice-counter u0)
  (var-set transaction-counter u0)
)


;; title: invoice-factor
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

