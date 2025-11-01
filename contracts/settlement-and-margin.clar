;; Settlement and Margin Contract
;; Handles mark-to-market, margin calls, and final settlement

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-POSITION-NOT-FOUND (err u301))
(define-constant ERR-CONTRACT-NOT-FOUND (err u302))
(define-constant ERR-INSUFFICIENT-MARGIN (err u303))
(define-constant ERR-ALREADY-SETTLED (err u304))
(define-constant ERR-NOT-EXPIRED (err u305))
(define-constant ERR-INVALID-MARGIN (err u306))

;; Margin requirements (basis points)
(define-constant INITIAL-MARGIN-RATE u2000)
(define-constant MAINTENANCE-MARGIN-RATE u1500)
(define-constant LIQUIDATION-PENALTY u500)

;; Scaling
(define-constant PRECISION u10000)

;; Data Variables
(define-data-var next-contract-id uint u1)
(define-data-var liquidation-fee-pool uint u0)

;; Data Maps
(define-map futures-contracts
  { contract-id: uint }
  {
    region-id: uint,
    strike-index: uint,
    expiry-height: uint,
    final-index: uint,
    settled: bool,
    created-at: uint
  }
)

(define-map position-margins
  { position-id: uint }
  {
    initial-margin: uint,
    maintenance-margin: uint,
    current-value: uint,
    last-marked: uint,
    margin-calls: uint,
    liquidated: bool
  }
)

(define-map margin-accounts
  { trader: principal }
  {
    total-margin: uint,
    available-margin: uint,
    locked-margin: uint,
    unrealized-pnl: int
  }
)

(define-map settlement-history
  { contract-id: uint, position-id: uint }
  {
    trader: principal,
    settlement-amount: int,
    settled-at: uint
  }
)

(define-map daily-marks
  { position-id: uint, date: uint }
  {
    mark-price: uint,
    pnl: int,
    margin-used: uint
  }
)

;; Private Functions

(define-private (calculate-required-margin (position-value uint) (margin-rate uint))
  (/ (* position-value margin-rate) PRECISION)
)

(define-private (calculate-pnl (entry-price uint) (current-price uint) (size uint) (is-long bool))
  (let
    (
      (price-diff (if is-long
        (if (>= current-price entry-price)
          (to-int (- current-price entry-price))
          (- 0 (to-int (- entry-price current-price)))
        )
        (if (>= entry-price current-price)
          (to-int (- entry-price current-price))
          (- 0 (to-int (- current-price entry-price)))
        )
      ))
    )
    (/ (* price-diff (to-int size)) (to-int PRECISION))
  )
)

(define-private (is-margin-sufficient (current-value uint) (maintenance-margin uint))
  (>= current-value maintenance-margin)
)

(define-private (update-margin-account (trader principal) (margin-delta int))
  (let
    (
      (account (default-to
        { total-margin: u0, available-margin: u0, locked-margin: u0, unrealized-pnl: 0 }
        (map-get? margin-accounts { trader: trader })
      ))
      (new-total (if (< margin-delta 0)
        (- (get total-margin account) (to-uint (- 0 margin-delta)))
        (+ (get total-margin account) (to-uint margin-delta))
      ))
    )
    (begin
      (map-set margin-accounts
        { trader: trader }
        (merge account { total-margin: new-total })
      )
      true
    )
  )
)

;; Public Functions

;; Create a new futures contract
(define-public (create-futures-contract (region-id uint) (strike-index uint) (expiry-height uint))
  (let
    ((contract-id (var-get next-contract-id)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> expiry-height stacks-block-height) ERR-NOT-EXPIRED)
    (map-set futures-contracts
      { contract-id: contract-id }
      {
        region-id: region-id,
        strike-index: strike-index,
        expiry-height: expiry-height,
        final-index: u0,
        settled: false,
        created-at: stacks-block-height
      }
    )
    (var-set next-contract-id (+ contract-id u1))
    (ok contract-id)
  )
)

;; Post initial margin for a position
(define-public (post-margin (position-id uint) (position-value uint) (trader principal))
  (let
    (
      (initial-margin (calculate-required-margin position-value INITIAL-MARGIN-RATE))
      (maintenance-margin (calculate-required-margin position-value MAINTENANCE-MARGIN-RATE))
    )
    (asserts! (> position-value u0) ERR-INVALID-MARGIN)
    (map-set position-margins
      { position-id: position-id }
      {
        initial-margin: initial-margin,
        maintenance-margin: maintenance-margin,
        current-value: position-value,
        last-marked: stacks-block-height,
        margin-calls: u0,
        liquidated: false
      }
    )
    (update-margin-account trader (to-int initial-margin))
    (ok initial-margin)
  )
)

;; Mark position to market
(define-public (mark-to-market (position-id uint) (current-price uint) (entry-price uint) (size uint) (is-long bool))
  (let
    (
      (margin (unwrap! (map-get? position-margins { position-id: position-id }) ERR-POSITION-NOT-FOUND))
      (pnl (calculate-pnl entry-price current-price size is-long))
      (new-value (if (< pnl 0)
        (- (get current-value margin) (to-uint (- 0 pnl)))
        (+ (get current-value margin) (to-uint pnl))
      ))
    )
    (asserts! (not (get liquidated margin)) ERR-POSITION-NOT-FOUND)
    (map-set position-margins
      { position-id: position-id }
      (merge margin {
        current-value: new-value,
        last-marked: stacks-block-height
      })
    )
    (map-set daily-marks
      { position-id: position-id, date: stacks-block-height }
      {
        mark-price: current-price,
        pnl: pnl,
        margin-used: (get maintenance-margin margin)
      }
    )
    (ok { new-value: new-value, pnl: pnl })
  )
)

;; Issue margin call
(define-public (issue-margin-call (position-id uint))
  (let
    (
      (margin (unwrap! (map-get? position-margins { position-id: position-id }) ERR-POSITION-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-margin-sufficient (get current-value margin) (get maintenance-margin margin))) ERR-INSUFFICIENT-MARGIN)
    (ok (map-set position-margins
      { position-id: position-id }
      (merge margin { margin-calls: (+ (get margin-calls margin) u1) })
    ))
  )
)

;; Liquidate undercollateralized position
(define-public (liquidate-position (position-id uint) (trader principal))
  (let
    (
      (margin (unwrap! (map-get? position-margins { position-id: position-id }) ERR-POSITION-NOT-FOUND))
      (penalty (calculate-required-margin (get current-value margin) LIQUIDATION-PENALTY))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-margin-sufficient (get current-value margin) (get maintenance-margin margin))) ERR-INSUFFICIENT-MARGIN)
    (asserts! (not (get liquidated margin)) ERR-POSITION-NOT-FOUND)
    (map-set position-margins
      { position-id: position-id }
      (merge margin { liquidated: true })
    )
    (var-set liquidation-fee-pool (+ (var-get liquidation-fee-pool) penalty))
    (update-margin-account trader (- 0 (to-int (get current-value margin))))
    (ok penalty)
  )
)

;; Settle expired contract
(define-public (settle-contract (contract-id uint) (final-index uint))
  (let
    (
      (contract (unwrap! (map-get? futures-contracts { contract-id: contract-id }) ERR-CONTRACT-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (>= stacks-block-height (get expiry-height contract)) ERR-NOT-EXPIRED)
    (asserts! (not (get settled contract)) ERR-ALREADY-SETTLED)
    (ok (map-set futures-contracts
      { contract-id: contract-id }
      (merge contract {
        final-index: final-index,
        settled: true
      })
    ))
  )
)

;; Calculate and record final settlement for a position
(define-public (finalize-position-settlement (contract-id uint) (position-id uint) (trader principal) (entry-price uint) (size uint) (is-long bool))
  (let
    (
      (contract (unwrap! (map-get? futures-contracts { contract-id: contract-id }) ERR-CONTRACT-NOT-FOUND))
      (final-pnl (calculate-pnl entry-price (get final-index contract) size is-long))
    )
    (asserts! (get settled contract) ERR-NOT-EXPIRED)
    (map-set settlement-history
      { contract-id: contract-id, position-id: position-id }
      {
        trader: trader,
        settlement-amount: final-pnl,
        settled-at: stacks-block-height
      }
    )
    (update-margin-account trader final-pnl)
    (ok final-pnl)
  )
)

;; Deposit additional margin
(define-public (add-margin (position-id uint) (amount uint) (trader principal))
  (let
    (
      (margin (unwrap! (map-get? position-margins { position-id: position-id }) ERR-POSITION-NOT-FOUND))
    )
    (asserts! (> amount u0) ERR-INVALID-MARGIN)
    (map-set position-margins
      { position-id: position-id }
      (merge margin { current-value: (+ (get current-value margin) amount) })
    )
    (update-margin-account trader (to-int amount))
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-position-margin (position-id uint))
  (map-get? position-margins { position-id: position-id })
)

(define-read-only (get-contract-info (contract-id uint))
  (map-get? futures-contracts { contract-id: contract-id })
)

(define-read-only (get-margin-account (trader principal))
  (map-get? margin-accounts { trader: trader })
)

(define-read-only (get-settlement-info (contract-id uint) (position-id uint))
  (map-get? settlement-history { contract-id: contract-id, position-id: position-id })
)

(define-read-only (get-daily-mark (position-id uint) (date uint))
  (map-get? daily-marks { position-id: position-id, date: date })
)

(define-read-only (check-margin-health (position-id uint))
  (match (map-get? position-margins { position-id: position-id })
    margin (ok {
      is-healthy: (is-margin-sufficient (get current-value margin) (get maintenance-margin margin)),
      margin-ratio: (/ (* (get current-value margin) PRECISION) (get maintenance-margin margin)),
      liquidated: (get liquidated margin)
    })
    ERR-POSITION-NOT-FOUND
  )
)

(define-read-only (get-liquidation-pool)
  (ok (var-get liquidation-fee-pool))
)

;; title: settlement-and-margin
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

