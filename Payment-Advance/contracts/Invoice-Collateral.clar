;; Invoice Factoring Platform - Decentralized Receivables Financing
;; This smart contract implements a peer-to-peer invoice factoring marketplace where businesses
;; can sell their outstanding invoices to investors at a discount for immediate liquidity.
;; Investors profit from the spread between the discounted purchase price and the full invoice
;; amount when debtors settle their obligations. The platform facilitates competitive bidding,
;; maintains participant credit histories, automates settlement workflows, and enforces
;; transparent fee structures for all marketplace transactions.

;; Error constants for transaction validation and state management
(define-constant ERR-UNAUTHORIZED-ACCESS (err u401))
(define-constant ERR-RESOURCE-NOT-FOUND (err u404))
(define-constant ERR-RESOURCE-ALREADY-EXISTS (err u409))
(define-constant ERR-INVALID-AMOUNT-VALUE (err u400))
(define-constant ERR-INVALID-DISCOUNT-RATE (err u402))
(define-constant ERR-INVOICE-ALREADY-FUNDED (err u410))
(define-constant ERR-INVOICE-NOT-FUNDED (err u411))
(define-constant ERR-DEADLINE-EXPIRED (err u412))
(define-constant ERR-INSUFFICIENT-BALANCE (err u413))
(define-constant ERR-PAYMENT-ALREADY-COMPLETED (err u414))
(define-constant ERR-INVALID-STATE-TRANSITION (err u415))
(define-constant ERR-OPERATION-FORBIDDEN (err u403))
(define-constant ERR-INVALID-DUE-DATE (err u416))
(define-constant ERR-SELF-DEALING-PROHIBITED (err u417))
(define-constant ERR-INVALID-PRINCIPAL-ADDRESS (err u418))
(define-constant ERR-INVALID-METADATA-FORMAT (err u419))

;; Platform administrator principal with elevated privileges
(define-constant contract-administrator tx-sender)

;; Platform fee charged on all successful transactions (250 basis points equals 2.5%)
(define-constant platform-fee-rate u250)

;; Maximum allowable discount rate to protect sellers (2000 basis points equals 20%)
(define-constant maximum-discount-rate u2000)

;; Invoice lifecycle state constants for tracking status progression
(define-constant invoice-status-pending u0)
(define-constant invoice-status-funded u1)
(define-constant invoice-status-settled u2)
(define-constant invoice-status-defaulted u3)
(define-constant invoice-status-cancelled u4)

;; Core invoice data structure storing all receivable details and transaction history
(define-map invoice-registry
  { invoice-identifier: uint }
  {
    original-seller: principal,
    obligated-debtor: principal,
    invoice-face-value: uint,
    discount-rate-bps: uint,
    advance-payment-amount: uint,
    maturity-block-height: uint,
    creation-block-height: uint,
    current-status: uint,
    purchasing-investor: (optional principal),
    funding-block-height: (optional uint),
    settlement-block-height: (optional uint),
    invoice-metadata-uri: (string-utf8 256)
  }
)

;; Participant profile tracking trading activity and creditworthiness metrics
(define-map participant-profiles
  { participant-address: principal }
  {
    invoices-issued-count: uint,
    invoices-purchased-count: uint,
    successful-settlements-count: uint,
    default-events-count: uint,
    creditworthiness-score: uint,
    identity-verified: bool
  }
)

;; Competitive offer storage for investor bids on available invoices
(define-map investor-bids
  { invoice-identifier: uint, bidding-investor: principal }
  {
    proposed-discount-bps: uint,
    bid-offer-amount: uint,
    bid-expiration-block: uint,
    bid-currently-active: bool
  }
)

;; Authorized identity verification agents with user approval privileges
(define-map verification-agents
  { agent-address: principal }
  { authorization-status: bool }
)

;; Sequential counter for generating unique invoice identifiers
(define-data-var next-invoice-identifier uint u1)

;; Accumulated platform revenue from transaction fees
(define-data-var accumulated-fee-balance uint u0)

;; Cumulative transaction volume processed through the platform
(define-data-var cumulative-trading-volume uint u0)

;; Circuit breaker flag for emergency platform suspension
(define-data-var platform-operations-paused bool false)

;; Read-only function to retrieve complete invoice details by identifier
(define-read-only (get-invoice-details (invoice-identifier uint))
  (map-get? invoice-registry { invoice-identifier: invoice-identifier })
)

;; Read-only function to fetch participant profile with default initialization for new users
(define-read-only (get-participant-profile (participant-address principal))
  (default-to
    { 
      invoices-issued-count: u0, 
      invoices-purchased-count: u0, 
      successful-settlements-count: u0, 
      default-events-count: u0, 
      creditworthiness-score: u50, 
      identity-verified: false 
    }
    (map-get? participant-profiles { participant-address: participant-address })
  )
)

;; Read-only function to retrieve specific bid information for an invoice and investor
(define-read-only (get-investor-bid (invoice-identifier uint) (bidding-investor principal))
  (map-get? investor-bids { invoice-identifier: invoice-identifier, bidding-investor: bidding-investor })
)

;; Pure function to calculate advance payment after applying discount rate
(define-read-only (calculate-advance-payment (invoice-face-value uint) (discount-rate-bps uint))
  (let ((discount-deduction (/ (* invoice-face-value discount-rate-bps) u10000)))
    (- invoice-face-value discount-deduction)
  )
)

;; Pure function to compute platform fee based on transaction amount
(define-read-only (calculate-platform-fee (transaction-amount uint))
  (/ (* transaction-amount platform-fee-rate) u10000)
)

;; Read-only function exposing aggregate platform metrics and operational status
(define-read-only (get-platform-statistics)
  {
    total-invoices-created: (- (var-get next-invoice-identifier) u1),
    accumulated-fee-balance: (var-get accumulated-fee-balance),
    cumulative-volume: (var-get cumulative-trading-volume),
    operations-paused: (var-get platform-operations-paused)
  }
)

;; Read-only function to determine if an invoice has exceeded its maturity date
(define-read-only (check-invoice-overdue (invoice-identifier uint))
  (match (get-invoice-details invoice-identifier)
    invoice-data (> block-height (get maturity-block-height invoice-data))
    true
  )
)

;; Read-only function to verify if an address has verification agent privileges
(define-read-only (check-verification-authority (agent-address principal))
  (default-to false (get authorization-status (map-get? verification-agents { agent-address: agent-address })))
)

;; Private helper function to update participant credit score based on payment outcomes
(define-private (update-credit-reputation (participant-address principal) (payment-successful bool))
  (let ((current-profile (get-participant-profile participant-address)))
    (map-set participant-profiles
      { participant-address: participant-address }
      (merge current-profile
        (if payment-successful
          (let ((adjusted-score (+ (get creditworthiness-score current-profile) u5)))
            { 
              successful-settlements-count: (+ (get successful-settlements-count current-profile) u1),
              default-events-count: (get default-events-count current-profile),
              creditworthiness-score: (if (> adjusted-score u100) u100 adjusted-score)
            }
          )
          (let ((current-rating (get creditworthiness-score current-profile)))
            { 
              successful-settlements-count: (get successful-settlements-count current-profile),
              default-events-count: (+ (get default-events-count current-profile) u1),
              creditworthiness-score: (if (< current-rating u10) u0 (- current-rating u10))
            }
          )
        )
      )
    )
  )
)

;; Private validation function to ensure discount rate is within acceptable bounds
(define-private (validate-discount-rate (discount-rate-bps uint))
  (and (> discount-rate-bps u0) (<= discount-rate-bps maximum-discount-rate))
)

;; Private validation function to ensure monetary amounts are positive
(define-private (validate-positive-amount (amount-value uint))
  (> amount-value u0)
)

;; Private validation function to ensure due date is in the future
(define-private (validate-future-date (maturity-block-height uint))
  (> maturity-block-height block-height)
)

;; Private validation function to check principal address validity and prevent system addresses
(define-private (validate-principal-address (participant-address principal))
  (and 
    (is-standard participant-address)
    (not (is-eq participant-address 'SP000000000000000000002Q6VF78))
    (not (is-eq participant-address contract-administrator))
  )
)

;; Private validation function to verify metadata URI format and length constraints
(define-private (validate-metadata-format (metadata-uri (string-utf8 256)))
  (and 
    (> (len metadata-uri) u0)
    (<= (len metadata-uri) u256)
    (or 
      (is-eq (unwrap-panic (slice? metadata-uri u0 u8)) u"https://")
      (is-eq (unwrap-panic (slice? metadata-uri u0 u7)) u"ipfs://")
    )
  )
)

;; Private sanitization function to provide safe fallback for invalid principals
(define-private (sanitize-principal-input (participant-address principal))
  (if (validate-principal-address participant-address) participant-address contract-administrator)
)

;; Public function to create a new invoice listing on the marketplace
;; Sellers provide debtor information, invoice value, discount terms, and maturity date
;; Returns unique invoice identifier upon successful creation
(define-public (create-invoice-listing 
  (obligated-debtor principal) 
  (invoice-face-value uint) 
  (discount-rate-bps uint) 
  (maturity-block-height uint) 
  (invoice-metadata-uri (string-utf8 256))
)
  (let (
    (invoice-identifier (var-get next-invoice-identifier))
    (advance-payment-amount (calculate-advance-payment invoice-face-value discount-rate-bps))
    (invoice-seller tx-sender)
  )
    (asserts! (not (var-get platform-operations-paused)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (validate-positive-amount invoice-face-value) ERR-INVALID-AMOUNT-VALUE)
    (asserts! (validate-discount-rate discount-rate-bps) ERR-INVALID-DISCOUNT-RATE)
    (asserts! (validate-future-date maturity-block-height) ERR-INVALID-DUE-DATE)
    (asserts! (validate-principal-address obligated-debtor) ERR-INVALID-PRINCIPAL-ADDRESS)
    (asserts! (validate-metadata-format invoice-metadata-uri) ERR-INVALID-METADATA-FORMAT)
    (asserts! (not (is-eq obligated-debtor invoice-seller)) ERR-SELF-DEALING-PROHIBITED)
    (asserts! (is-none (get-invoice-details invoice-identifier)) ERR-RESOURCE-ALREADY-EXISTS)
    
    (map-set invoice-registry
      { invoice-identifier: invoice-identifier }
      {
        original-seller: invoice-seller,
        obligated-debtor: obligated-debtor,
        invoice-face-value: invoice-face-value,
        discount-rate-bps: discount-rate-bps,
        advance-payment-amount: advance-payment-amount,
        maturity-block-height: maturity-block-height,
        creation-block-height: block-height,
        current-status: invoice-status-pending,
        purchasing-investor: none,
        funding-block-height: none,
        settlement-block-height: none,
        invoice-metadata-uri: invoice-metadata-uri
      }
    )
    
    (let ((seller-profile (get-participant-profile invoice-seller)))
      (map-set participant-profiles
        { participant-address: invoice-seller }
        (merge seller-profile { invoices-issued-count: (+ (get invoices-issued-count seller-profile) u1) })
      )
    )
    
    (var-set next-invoice-identifier (+ invoice-identifier u1))
    
    (ok invoice-identifier)
  )
)

;; Public function allowing investors to purchase an invoice immediately at listed terms
;; Transfers advance payment to seller after deducting platform fee
;; Updates invoice status to funded and records investor ownership
(define-public (purchase-invoice-immediately (invoice-identifier uint))
  (let (
    (invoice-data (unwrap! (get-invoice-details invoice-identifier) ERR-RESOURCE-NOT-FOUND))
    (purchasing-investor tx-sender)
    (advance-payment-amount (get advance-payment-amount invoice-data))
    (platform-fee (calculate-platform-fee advance-payment-amount))
    (seller-payout (- advance-payment-amount platform-fee))
  )
    (asserts! (not (var-get platform-operations-paused)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-eq (get current-status invoice-data) invoice-status-pending) ERR-INVOICE-ALREADY-FUNDED)
    (asserts! (not (check-invoice-overdue invoice-identifier)) ERR-DEADLINE-EXPIRED)
    (asserts! (not (is-eq purchasing-investor (get original-seller invoice-data))) ERR-SELF-DEALING-PROHIBITED)
    
    (try! (stx-transfer? seller-payout purchasing-investor (get original-seller invoice-data)))
    (try! (stx-transfer? platform-fee purchasing-investor contract-administrator))
    
    (map-set invoice-registry
      { invoice-identifier: invoice-identifier }
      (merge invoice-data {
        current-status: invoice-status-funded,
        purchasing-investor: (some purchasing-investor),
        funding-block-height: (some block-height)
      })
    )
    
    (let ((investor-profile (get-participant-profile purchasing-investor)))
      (map-set participant-profiles
        { participant-address: purchasing-investor }
        (merge investor-profile { invoices-purchased-count: (+ (get invoices-purchased-count investor-profile) u1) })
      )
    )
    
    (var-set accumulated-fee-balance (+ (var-get accumulated-fee-balance) platform-fee))
    (var-set cumulative-trading-volume (+ (var-get cumulative-trading-volume) advance-payment-amount))
    
    (ok true)
  )
)

;; Public function for debtors or sellers to settle an invoice with full payment
;; Transfers face value to the investor who purchased the invoice
;; Updates invoice status to settled and improves credit scores for all parties
(define-public (settle-invoice-payment (invoice-identifier uint))
  (let (
    (invoice-data (unwrap! (get-invoice-details invoice-identifier) ERR-RESOURCE-NOT-FOUND))
    (payment-sender tx-sender)
    (invoice-face-value (get invoice-face-value invoice-data))
    (invoice-owner (unwrap! (get purchasing-investor invoice-data) ERR-INVOICE-NOT-FUNDED))
  )
    (asserts! (not (var-get platform-operations-paused)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-eq (get current-status invoice-data) invoice-status-funded) ERR-INVALID-STATE-TRANSITION)
    (asserts! (or (is-eq payment-sender (get obligated-debtor invoice-data)) (is-eq payment-sender (get original-seller invoice-data))) ERR-OPERATION-FORBIDDEN)
    
    (try! (stx-transfer? invoice-face-value payment-sender invoice-owner))
    
    (map-set invoice-registry
      { invoice-identifier: invoice-identifier }
      (merge invoice-data {
        current-status: invoice-status-settled,
        settlement-block-height: (some block-height)
      })
    )
    
    (update-credit-reputation (get original-seller invoice-data) true)
    (update-credit-reputation invoice-owner true)
    
    (ok true)
  )
)

;; Public function to mark a funded invoice as defaulted after maturity date passes
;; Only the investor or administrator can trigger default status
;; Negatively impacts seller's credit reputation score
(define-public (declare-invoice-default (invoice-identifier uint))
  (let (
    (invoice-data (unwrap! (get-invoice-details invoice-identifier) ERR-RESOURCE-NOT-FOUND))
    (function-caller tx-sender)
    (invoice-owner (unwrap! (get purchasing-investor invoice-data) ERR-INVOICE-NOT-FUNDED))
  )
    (asserts! (or (is-eq function-caller invoice-owner) (is-eq function-caller contract-administrator)) ERR-OPERATION-FORBIDDEN)
    (asserts! (is-eq (get current-status invoice-data) invoice-status-funded) ERR-INVALID-STATE-TRANSITION)
    (asserts! (check-invoice-overdue invoice-identifier) ERR-DEADLINE-EXPIRED)
    
    (map-set invoice-registry
      { invoice-identifier: invoice-identifier }
      (merge invoice-data { current-status: invoice-status-defaulted })
    )
    
    (update-credit-reputation (get original-seller invoice-data) false)
    
    (ok true)
  )
)

;; Public function allowing sellers to cancel their unfunded invoice listings
;; Only the original seller can cancel their own pending invoices
;; Invoice must be in pending status without any accepted bids
(define-public (cancel-invoice-listing (invoice-identifier uint))
  (let (
    (invoice-data (unwrap! (get-invoice-details invoice-identifier) ERR-RESOURCE-NOT-FOUND))
    (function-caller tx-sender)
  )
    (asserts! (is-eq function-caller (get original-seller invoice-data)) ERR-OPERATION-FORBIDDEN)
    (asserts! (is-eq (get current-status invoice-data) invoice-status-pending) ERR-INVALID-STATE-TRANSITION)
    
    (map-set invoice-registry
      { invoice-identifier: invoice-identifier }
      (merge invoice-data { current-status: invoice-status-cancelled })
    )
    
    (ok true)
  )
)

;; Public function for investors to submit competitive bids on pending invoices
;; Bids specify custom discount rates and expiration times for seller consideration
;; Enables price discovery and competitive marketplace dynamics
(define-public (submit-competitive-bid (invoice-identifier uint) (proposed-discount-bps uint) (bid-expiration-block uint))
  (let (
    (invoice-data (unwrap! (get-invoice-details invoice-identifier) ERR-RESOURCE-NOT-FOUND))
    (bidding-investor tx-sender)
    (bid-offer-amount (calculate-advance-payment (get invoice-face-value invoice-data) proposed-discount-bps))
  )
    (asserts! (not (var-get platform-operations-paused)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-eq (get current-status invoice-data) invoice-status-pending) ERR-INVALID-STATE-TRANSITION)
    (asserts! (validate-discount-rate proposed-discount-bps) ERR-INVALID-DISCOUNT-RATE)
    (asserts! (> bid-expiration-block block-height) ERR-INVALID-DUE-DATE)
    (asserts! (not (is-eq bidding-investor (get original-seller invoice-data))) ERR-SELF-DEALING-PROHIBITED)
    
    (map-set investor-bids
      { invoice-identifier: invoice-identifier, bidding-investor: bidding-investor }
      {
        proposed-discount-bps: proposed-discount-bps,
        bid-offer-amount: bid-offer-amount,
        bid-expiration-block: bid-expiration-block,
        bid-currently-active: true
      }
    )
    
    (ok true)
  )
)

;; Public function for sellers to accept a specific investor's bid and execute funding
;; Transfers bid amount to seller after deducting platform fee
;; Updates invoice with accepted terms and deactivates the winning bid
(define-public (accept-investor-bid (invoice-identifier uint) (bidding-investor principal))
  (let (
    (invoice-data (unwrap! (get-invoice-details invoice-identifier) ERR-RESOURCE-NOT-FOUND))
    (bid-data (unwrap! (get-investor-bid invoice-identifier bidding-investor) ERR-RESOURCE-NOT-FOUND))
    (invoice-seller tx-sender)
    (bid-offer-amount (get bid-offer-amount bid-data))
    (platform-fee (calculate-platform-fee bid-offer-amount))
    (seller-payout (- bid-offer-amount platform-fee))
  )
    (asserts! (not (var-get platform-operations-paused)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-eq invoice-seller (get original-seller invoice-data)) ERR-OPERATION-FORBIDDEN)
    (asserts! (is-eq (get current-status invoice-data) invoice-status-pending) ERR-INVALID-STATE-TRANSITION)
    (asserts! (get bid-currently-active bid-data) ERR-INVALID-STATE-TRANSITION)
    (asserts! (> (get bid-expiration-block bid-data) block-height) ERR-DEADLINE-EXPIRED)
    (asserts! (validate-principal-address bidding-investor) ERR-INVALID-PRINCIPAL-ADDRESS)
    
    (try! (stx-transfer? seller-payout bidding-investor invoice-seller))
    (try! (stx-transfer? platform-fee bidding-investor contract-administrator))
    
    (map-set invoice-registry
      { invoice-identifier: invoice-identifier }
      (merge invoice-data {
        current-status: invoice-status-funded,
        purchasing-investor: (some bidding-investor),
        funding-block-height: (some block-height),
        discount-rate-bps: (get proposed-discount-bps bid-data),
        advance-payment-amount: bid-offer-amount
      })
    )
    
    (map-set investor-bids
      { invoice-identifier: invoice-identifier, bidding-investor: bidding-investor }
      (merge bid-data { bid-currently-active: false })
    )
    
    (var-set accumulated-fee-balance (+ (var-get accumulated-fee-balance) platform-fee))
    (var-set cumulative-trading-volume (+ (var-get cumulative-trading-volume) bid-offer-amount))
    
    (ok true)
  )
)

;; Public function to grant identity verification status to a participant
;; Only administrator or authorized verification agents can verify users
;; Verified status enhances participant trustworthiness in the marketplace
(define-public (verify-participant-identity (participant-address principal))
  (let ((validated-address (sanitize-principal-input participant-address)))
    (asserts! (or 
      (is-eq tx-sender contract-administrator) 
      (check-verification-authority tx-sender)
    ) ERR-OPERATION-FORBIDDEN)
    (asserts! (validate-principal-address validated-address) ERR-INVALID-PRINCIPAL-ADDRESS)
    
    (let ((participant-profile (get-participant-profile validated-address)))
      (map-set participant-profiles
        { participant-address: validated-address }
        (merge participant-profile { identity-verified: true })
      )
    )
    
    (ok true)
  )
)

;; Public function to authorize a new address as an identity verification agent
;; Only the contract administrator can grant verification privileges
;; Enables decentralized identity verification through trusted agents
(define-public (authorize-verification-agent (agent-address principal))
  (begin
    (asserts! (is-eq tx-sender contract-administrator) ERR-OPERATION-FORBIDDEN)
    (asserts! (validate-principal-address agent-address) ERR-INVALID-PRINCIPAL-ADDRESS)
    
    (map-set verification-agents
      { agent-address: agent-address }
      { authorization-status: true }
    )
    
    (ok true)
  )
)

;; Public function to revoke verification agent privileges from an address
;; Only the contract administrator can remove authorization status
;; Provides governance control over the verification agent network
(define-public (revoke-verification-agent (agent-address principal))
  (let ((validated-address (sanitize-principal-input agent-address)))
    (asserts! (is-eq tx-sender contract-administrator) ERR-OPERATION-FORBIDDEN)
    (asserts! (validate-principal-address validated-address) ERR-INVALID-PRINCIPAL-ADDRESS)
    
    (map-set verification-agents
      { agent-address: validated-address }
      { authorization-status: false }
    )
    
    (ok true)
  )
)

;; Public function to activate emergency pause on all platform operations
;; Only the contract administrator can trigger the circuit breaker
;; Prevents new transactions during security incidents or critical maintenance
(define-public (pause-platform-operations)
  (begin
    (asserts! (is-eq tx-sender contract-administrator) ERR-OPERATION-FORBIDDEN)
    (var-set platform-operations-paused true)
    (ok true)
  )
)

;; Public function to resume normal platform operations after emergency pause
;; Only the contract administrator can lift the operational suspension
;; Restores full marketplace functionality after issues are resolved
(define-public (resume-platform-operations)
  (begin
    (asserts! (is-eq tx-sender contract-administrator) ERR-OPERATION-FORBIDDEN)
    (var-set platform-operations-paused false)
    (ok true)
  )
)

;; Public function to withdraw accumulated platform fees to administrator address
;; Only the contract administrator can extract collected revenue
;; Ensures sufficient balance exists before transfer to prevent failures
(define-public (withdraw-platform-fees (withdrawal-amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-administrator) ERR-OPERATION-FORBIDDEN)
    (asserts! (<= withdrawal-amount (var-get accumulated-fee-balance)) ERR-INSUFFICIENT-BALANCE)
    
    (try! (stx-transfer? withdrawal-amount (as-contract tx-sender) contract-administrator))
    (var-set accumulated-fee-balance (- (var-get accumulated-fee-balance) withdrawal-amount))
    
    (ok true)
  )
)