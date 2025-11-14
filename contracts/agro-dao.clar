;; Agro Logistics DAO
;; A coordination system for farmers and transporters with transparent pricing and token governance.

;; ===================================
;; Constants and errors
;; ===================================

(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-farmer (err u101))
(define-constant err-not-transporter (err u102))
(define-constant err-already-registered (err u103))
(define-constant err-shipment-not-found (err u104))
(define-constant err-insufficient-balance (err u105))
(define-constant err-bid-below-reserve (err u106))
(define-constant err-not-shipment-owner (err u107))
(define-constant err-shipment-not-open (err u108))
(define-constant err-bid-not-found (err u109))
(define-constant err-already-matched (err u110))
(define-constant err-not-matched (err u111))
(define-constant err-transfer-failed (err u112))
(define-constant err-invalid-amount (err u113))
(define-constant err-proposal-not-found (err u114))
(define-constant err-proposal-expired (err u115))
(define-constant err-proposal-not-passed (err u116))
(define-constant err-already-voted (err u117))
(define-constant err-zero-balance (err u118))

;; Shipment statuses
(define-constant status-open u1)
(define-constant status-matched u2)
(define-constant status-completed u3)
(define-constant status-cancelled u4)

;; Governance constants
(define-constant basis-points u10000)

;; ===================================
;; Data variables
;; ===================================

;; Token state
(define-data-var token-name (string-ascii 32) "AgroToken")
(define-data-var token-symbol (string-ascii 10) "AGRO")
(define-data-var token-decimals uint u6)
(define-data-var total-supply uint u0)

;; Shipment tracking
(define-data-var next-shipment-id uint u1)

;; Governance
(define-data-var protocol-fee-bps uint u250) ;; 2.5%
(define-data-var min-quorum-bps uint u1000) ;; 10%
(define-data-var proposal-duration uint u1440) ;; ~10 days in blocks
(define-data-var treasury principal contract-owner)
(define-data-var next-proposal-id uint u1)

;; ===================================
;; Data maps
;; ===================================

;; Token balances
(define-map balances principal uint)

;; User registrations
(define-map farmers principal bool)
(define-map transporters principal bool)

;; Shipments: keyed by shipment-id
(define-map shipments
  uint
  {
    owner: principal,
    origin: (string-utf8 100),
    destination: (string-utf8 100),
    cargo-type: (string-utf8 50),
    weight-kg: uint,
    reserve-price: uint,
    status: uint,
    selected-bidder: (optional principal),
    escrow-amount: uint,
    created-at: uint
  }
)

;; Bids: keyed by (shipment-id, bidder)
(define-map bids
  { shipment-id: uint, bidder: principal }
  { amount: uint, timestamp: uint }
)

;; Proposals
(define-map proposals
  uint
  {
    proposer: principal,
    param-name: (string-ascii 30),
    new-value: uint,
    votes-for: uint,
    votes-against: uint,
    start-block: uint,
    end-block: uint,
    executed: bool
  }
)

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  { vote-for: bool, weight: uint }
)

;; ===================================
;; Read-only functions
;; ===================================

(define-read-only (get-balance (account principal))
  (default-to u0 (map-get? balances account))
)

(define-read-only (get-total-supply)
  (var-get total-supply)
)

(define-read-only (get-token-name)
  (ok (var-get token-name))
)

(define-read-only (get-token-symbol)
  (ok (var-get token-symbol))
)

(define-read-only (get-token-decimals)
  (ok (var-get token-decimals))
)

(define-read-only (is-farmer (user principal))
  (default-to false (map-get? farmers user))
)

(define-read-only (is-transporter (user principal))
  (default-to false (map-get? transporters user))
)

(define-read-only (get-shipment (shipment-id uint))
  (map-get? shipments shipment-id)
)

(define-read-only (get-bid (shipment-id uint) (bidder principal))
  (map-get? bids { shipment-id: shipment-id, bidder: bidder })
)

(define-read-only (get-protocol-fee-bps)
  (var-get protocol-fee-bps)
)

(define-read-only (get-min-quorum-bps)
  (var-get min-quorum-bps)
)

(define-read-only (get-proposal-duration)
  (var-get proposal-duration)
)

(define-read-only (get-treasury)
  (var-get treasury)
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })
)

;; ===================================
;; Token functions
;; ===================================

(define-private (transfer-internal (from principal) (to principal) (amount uint))
  (let
    (
      (from-balance (get-balance from))
      (to-balance (get-balance to))
    )
    (asserts! (>= from-balance amount) err-insufficient-balance)
    (map-set balances from (- from-balance amount))
    (map-set balances to (+ to-balance amount))
    (ok true)
  )
)

(define-public (transfer (amount uint) (sender principal) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender sender) err-owner-only)
    (transfer-internal sender recipient amount)
  )
)

(define-public (mint (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> amount u0) err-invalid-amount)
    (let
      (
        (current-balance (get-balance recipient))
        (current-supply (var-get total-supply))
      )
      (map-set balances recipient (+ current-balance amount))
      (var-set total-supply (+ current-supply amount))
      (ok true)
    )
  )
)

;; ===================================
;; Registration functions
;; ===================================

(define-public (register-farmer)
  (begin
    (asserts! (is-none (map-get? farmers tx-sender)) err-already-registered)
    (map-set farmers tx-sender true)
    (ok true)
  )
)

(define-public (register-transporter)
  (begin
    (asserts! (is-none (map-get? transporters tx-sender)) err-already-registered)
    (map-set transporters tx-sender true)
    (ok true)
  )
)

;; ===================================
;; Shipment functions
;; ===================================

(define-public (create-shipment
    (origin (string-utf8 100))
    (destination (string-utf8 100))
    (cargo-type (string-utf8 50))
    (weight-kg uint)
    (reserve-price uint)
  )
  (let
    (
      (shipment-id (var-get next-shipment-id))
    )
    (asserts! (is-farmer tx-sender) err-not-farmer)
    (asserts! (> reserve-price u0) err-invalid-amount)
    (asserts! (> weight-kg u0) err-invalid-amount)
    (map-set shipments shipment-id
      {
        owner: tx-sender,
        origin: origin,
        destination: destination,
        cargo-type: cargo-type,
        weight-kg: weight-kg,
        reserve-price: reserve-price,
        status: status-open,
        selected-bidder: none,
        escrow-amount: u0,
        created-at: burn-block-height
      }
    )
    (var-set next-shipment-id (+ shipment-id u1))
    (ok shipment-id)
  )
)

(define-public (place-bid (shipment-id uint) (amount uint))
  (let
    (
      (shipment (unwrap! (map-get? shipments shipment-id) err-shipment-not-found))
    )
    (asserts! (is-transporter tx-sender) err-not-transporter)
    (asserts! (is-eq (get status shipment) status-open) err-shipment-not-open)
    (asserts! (>= amount (get reserve-price shipment)) err-bid-below-reserve)
    (asserts! (>= (get-balance tx-sender) amount) err-insufficient-balance)
    (map-set bids
      { shipment-id: shipment-id, bidder: tx-sender }
      { amount: amount, timestamp: burn-block-height }
    )
    (ok true)
  )
)

(define-public (select-winner (shipment-id uint) (winning-bidder principal))
  (let
    (
      (shipment (unwrap! (map-get? shipments shipment-id) err-shipment-not-found))
      (bid (unwrap! (map-get? bids { shipment-id: shipment-id, bidder: winning-bidder }) err-bid-not-found))
      (bid-amount (get amount bid))
    )
    (asserts! (is-eq tx-sender (get owner shipment)) err-not-shipment-owner)
    (asserts! (is-eq (get status shipment) status-open) err-shipment-not-open)
    (try! (transfer-internal winning-bidder (as-contract tx-sender) bid-amount))
    (map-set shipments shipment-id
      (merge shipment
        {
          status: status-matched,
          selected-bidder: (some winning-bidder),
          escrow-amount: bid-amount
        }
      )
    )
    (ok true)
  )
)

(define-public (complete-shipment (shipment-id uint))
  (let
    (
      (shipment (unwrap! (map-get? shipments shipment-id) err-shipment-not-found))
      (winner (unwrap! (get selected-bidder shipment) err-not-matched))
      (escrow-amt (get escrow-amount shipment))
      (fee-bps (var-get protocol-fee-bps))
      (fee-amount (/ (* escrow-amt fee-bps) basis-points))
      (payout (- escrow-amt fee-amount))
      (treasury-addr (var-get treasury))
    )
    (asserts! (is-eq tx-sender (get owner shipment)) err-not-shipment-owner)
    (asserts! (is-eq (get status shipment) status-matched) err-not-matched)
    (try! (as-contract (transfer-internal tx-sender winner payout)))
    (try! (as-contract (transfer-internal tx-sender treasury-addr fee-amount)))
    (map-set shipments shipment-id
      (merge shipment { status: status-completed })
    )
    (ok true)
  )
)

(define-public (cancel-shipment (shipment-id uint))
  (let
    (
      (shipment (unwrap! (map-get? shipments shipment-id) err-shipment-not-found))
    )
    (asserts! (is-eq tx-sender (get owner shipment)) err-not-shipment-owner)
    (asserts! (is-eq (get status shipment) status-open) err-shipment-not-open)
    (map-set shipments shipment-id
      (merge shipment { status: status-cancelled })
    )
    (ok true)
  )
)

;; ===================================
;; Governance functions
;; ===================================

(define-public (propose-param-change (param-name (string-ascii 30)) (new-value uint))
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (voter-balance (get-balance tx-sender))
      (duration (var-get proposal-duration))
    )
    (asserts! (> voter-balance u0) err-zero-balance)
    (map-set proposals proposal-id
      {
        proposer: tx-sender,
        param-name: param-name,
        new-value: new-value,
        votes-for: u0,
        votes-against: u0,
        start-block: burn-block-height,
        end-block: (+ burn-block-height duration),
        executed: false
      }
    )
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (voter-balance (get-balance tx-sender))
      (existing-vote (map-get? proposal-votes { proposal-id: proposal-id, voter: tx-sender }))
    )
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (> voter-balance u0) err-zero-balance)
    (asserts! (<= burn-block-height (get end-block proposal)) err-proposal-expired)
    (map-set proposal-votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote-for: vote-for, weight: voter-balance }
    )
    (if vote-for
      (map-set proposals proposal-id
        (merge proposal { votes-for: (+ (get votes-for proposal) voter-balance) })
      )
      (map-set proposals proposal-id
        (merge proposal { votes-against: (+ (get votes-against proposal) voter-balance) })
      )
    )
    (ok true)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (total-supply-val (var-get total-supply))
      (quorum-bps (var-get min-quorum-bps))
      (required-votes (/ (* total-supply-val quorum-bps) basis-points))
      (param (get param-name proposal))
      (value (get new-value proposal))
    )
    (asserts! (not (get executed proposal)) err-proposal-not-passed)
    (asserts! (> burn-block-height (get end-block proposal)) err-proposal-not-passed)
    (asserts! (>= (get votes-for proposal) required-votes) err-proposal-not-passed)
    (asserts! (> (get votes-for proposal) (get votes-against proposal)) err-proposal-not-passed)
    (if (is-eq param "protocol-fee-bps")
      (var-set protocol-fee-bps value)
      (if (is-eq param "min-quorum-bps")
        (var-set min-quorum-bps value)
        (if (is-eq param "proposal-duration")
          (var-set proposal-duration value)
          false
        )
      )
    )
    (map-set proposals proposal-id
      (merge proposal { executed: true })
    )
    (ok true)
  )
)

(define-public (update-treasury (new-treasury principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set treasury new-treasury)
    (ok true)
  )
)

;; title: agro-dao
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

