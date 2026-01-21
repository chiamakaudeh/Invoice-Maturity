# Invoice Factoring Platform - Decentralized Receivables Financing

## Overview

This smart contract implements a peer-to-peer invoice factoring marketplace built on the Stacks blockchain. The platform enables businesses to sell their outstanding invoices to investors at a discount for immediate liquidity, while investors profit from the spread between the discounted purchase price and the full invoice amount when debtors settle their obligations.

## Key Features

- **Immediate Liquidity**: Businesses can convert outstanding invoices into immediate cash
- **Competitive Bidding**: Investors can submit custom bids with their own discount rates
- **Credit Tracking**: Automatic credit score management based on payment history
- **Identity Verification**: Trusted agent network for participant verification
- **Emergency Controls**: Circuit breaker functionality for platform security
- **Transparent Fees**: Fixed 2.5% platform fee on all transactions

## Core Concepts

### Invoice Lifecycle

1. **Pending**: Invoice listed on marketplace, awaiting funding
2. **Funded**: Investor has purchased the invoice
3. **Settled**: Debtor has paid the full invoice amount
4. **Defaulted**: Invoice overdue and marked as non-performing
5. **Cancelled**: Seller cancelled the listing before funding

### Participants

- **Sellers**: Businesses with outstanding invoices seeking immediate payment
- **Investors**: Capital providers who purchase invoices at a discount
- **Debtors**: Entities obligated to pay the invoice amount
- **Verification Agents**: Authorized parties who can verify participant identities
- **Administrator**: Platform operator with elevated privileges

## Technical Specifications

### Constants

- **Platform Fee**: 2.5% (250 basis points)
- **Maximum Discount Rate**: 20% (2000 basis points)
- **Default Credit Score**: 50 (out of 100)

### Error Codes

- `u401`: Unauthorized access
- `u404`: Resource not found
- `u409`: Resource already exists
- `u400`: Invalid amount value
- `u402`: Invalid discount rate
- `u410`: Invoice already funded
- `u411`: Invoice not funded
- `u412`: Deadline expired
- `u413`: Insufficient balance
- `u414`: Payment already completed
- `u415`: Invalid state transition
- `u403`: Operation forbidden
- `u416`: Invalid due date
- `u417`: Self-dealing prohibited
- `u418`: Invalid principal address
- `u419`: Invalid metadata format

## Core Functions

### Invoice Management

#### create-invoice-listing

Creates a new invoice listing on the marketplace.

**Parameters:**
- `obligated-debtor`: Principal address of the entity obligated to pay
- `invoice-face-value`: Full amount of the invoice in microSTX
- `discount-rate-bps`: Discount rate in basis points (1-2000)
- `maturity-block-height`: Block height when invoice is due
- `invoice-metadata-uri`: URI for additional invoice documentation

**Returns:** Unique invoice identifier

**Validations:**
- Platform must not be paused
- Invoice value must be positive
- Discount rate must be between 0.01% and 20%
- Due date must be in the future
- Debtor address must be valid
- Metadata URI must be valid HTTPS or IPFS link
- Seller cannot be the same as debtor

#### purchase-invoice-immediately

Allows an investor to purchase an invoice at the listed terms.

**Parameters:**
- `invoice-identifier`: Unique ID of the invoice to purchase

**Effects:**
- Transfers advance payment to seller (minus platform fee)
- Updates invoice status to funded
- Records investor as owner
- Updates platform statistics

#### settle-invoice-payment

Settles an invoice with full payment to the investor.

**Parameters:**
- `invoice-identifier`: Unique ID of the invoice to settle

**Requirements:**
- Caller must be the debtor or original seller
- Invoice must be in funded status
- Full face value transferred to investor

**Effects:**
- Updates invoice status to settled
- Improves credit scores for seller and investor

#### declare-invoice-default

Marks a funded invoice as defaulted after maturity.

**Parameters:**
- `invoice-identifier`: Unique ID of the invoice to default

**Requirements:**
- Caller must be investor or administrator
- Invoice must be funded and overdue

**Effects:**
- Updates invoice status to defaulted
- Decreases seller's credit score

#### cancel-invoice-listing

Cancels a pending invoice listing.

**Parameters:**
- `invoice-identifier`: Unique ID of the invoice to cancel

**Requirements:**
- Caller must be the original seller
- Invoice must be in pending status

### Bidding System

#### submit-competitive-bid

Allows investors to submit custom bids on pending invoices.

**Parameters:**
- `invoice-identifier`: Unique ID of the target invoice
- `proposed-discount-bps`: Proposed discount rate in basis points
- `bid-expiration-block`: Block height when bid expires

**Requirements:**
- Invoice must be pending
- Discount rate must be valid
- Expiration must be in the future
- Bidder cannot be the seller

#### accept-investor-bid

Allows sellers to accept a specific investor bid.

**Parameters:**
- `invoice-identifier`: Unique ID of the invoice
- `bidding-investor`: Principal address of the bidding investor

**Requirements:**
- Caller must be the invoice seller
- Invoice must be pending
- Bid must be active and not expired

**Effects:**
- Transfers bid amount to seller (minus platform fee)
- Updates invoice with accepted terms
- Deactivates the winning bid

### Identity Management

#### verify-participant-identity

Grants verified status to a participant.

**Parameters:**
- `participant-address`: Principal to verify

**Requirements:**
- Caller must be administrator or authorized verification agent

#### authorize-verification-agent

Grants verification privileges to an address.

**Parameters:**
- `agent-address`: Principal to authorize

**Requirements:**
- Caller must be administrator

#### revoke-verification-agent

Removes verification privileges from an address.

**Parameters:**
- `agent-address`: Principal to revoke

**Requirements:**
- Caller must be administrator

### Platform Administration

#### pause-platform-operations

Activates emergency pause on all platform operations.

**Requirements:**
- Caller must be administrator

#### resume-platform-operations

Resumes normal platform operations.

**Requirements:**
- Caller must be administrator

#### withdraw-platform-fees

Withdraws accumulated platform fees.

**Parameters:**
- `withdrawal-amount`: Amount to withdraw in microSTX

**Requirements:**
- Caller must be administrator
- Sufficient balance must exist

## Read-Only Functions

### get-invoice-details

Retrieves complete invoice information.

**Parameters:**
- `invoice-identifier`: Invoice ID to query

**Returns:** Invoice data map or none

### get-participant-profile

Fetches participant profile with trading history.

**Parameters:**
- `participant-address`: Principal to query

**Returns:** Profile data with defaults for new users

### get-investor-bid

Retrieves specific bid information.

**Parameters:**
- `invoice-identifier`: Invoice ID
- `bidding-investor`: Investor principal

**Returns:** Bid data or none

### calculate-advance-payment

Calculates advance payment after discount.

**Parameters:**
- `invoice-face-value`: Full invoice amount
- `discount-rate-bps`: Discount rate in basis points

**Returns:** Advance payment amount

### calculate-platform-fee

Computes platform fee for a transaction.

**Parameters:**
- `transaction-amount`: Transaction amount in microSTX

**Returns:** Platform fee amount

### get-platform-statistics

Returns aggregate platform metrics.

**Returns:** Object with total invoices, accumulated fees, volume, and pause status

### check-invoice-overdue

Determines if an invoice has exceeded maturity.

**Parameters:**
- `invoice-identifier`: Invoice ID to check

**Returns:** Boolean indicating overdue status

### check-verification-authority

Verifies if an address has verification agent privileges.

**Parameters:**
- `agent-address`: Principal to check

**Returns:** Boolean indicating authorization status

## Credit Score System

Participant credit scores range from 0 to 100, with 50 as the default.

**Score Adjustments:**
- Successful settlement: +5 points (capped at 100)
- Default event: -10 points (floored at 0)

Credit scores help participants assess counterparty risk and build reputation over time.

## Security Features

### Input Validation

- All monetary amounts must be positive
- Discount rates must be within 0.01% to 20% range
- Due dates must be in the future
- Principal addresses validated against system addresses
- Metadata URIs must be valid HTTPS or IPFS links
- Self-dealing prohibited (seller cannot buy own invoices)

### Access Controls

- Function-level authorization checks
- Administrator-only functions for platform management
- Participant-specific operations restricted to authorized users
- Emergency pause mechanism for platform-wide suspension

### State Management

- Strict invoice state transitions enforced
- Prevents double-funding and double-settlement
- Expiration checks on bids and invoices
- Balance verification before transfers

## Usage Example

### Seller Workflow

1. Call `create-invoice-listing` with debtor details, amount, discount rate, and maturity date
2. Wait for investor to either purchase immediately or submit bids
3. If bids received, call `accept-investor-bid` to accept preferred terms
4. Once debtor pays, debtor or seller calls `settle-invoice-payment`

### Investor Workflow

1. Query available invoices using `get-invoice-details`
2. Review seller credit using `get-participant-profile`
3. Either call `purchase-invoice-immediately` for instant purchase or `submit-competitive-bid` to negotiate terms
4. Wait for settlement or call `declare-invoice-default` if invoice becomes overdue
5. Receive payment when debtor settles

## Best Practices

- Always verify participant identity status before large transactions
- Monitor credit scores to assess counterparty risk
- Set appropriate expiration dates on bids
- Include comprehensive documentation in metadata URIs
- Track maturity dates to identify potential defaults early
- Consider competitive bidding for better terms on high-value invoices