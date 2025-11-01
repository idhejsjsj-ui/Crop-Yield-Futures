;; Yield Index Oracle Contract
;; Combines NDVI, rainfall, and temperature data into yield indices

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-DATA (err u101))
(define-constant ERR-REGION-NOT-FOUND (err u102))
(define-constant ERR-ALREADY-EXISTS (err u103))
(define-constant ERR-STALE-DATA (err u104))

;; Scaling factors for precision
(define-constant SCALE-FACTOR u10000)
(define-constant MIN-NDVI u0)
(define-constant MAX-NDVI u10000)
(define-constant MIN-RAINFALL u0)
(define-constant MAX-RAINFALL u100000)
(define-constant MIN-TEMPERATURE u15000)
(define-constant MAX-TEMPERATURE u35000)

;; Data Variables
(define-data-var next-region-id uint u1)
(define-data-var oracle-operators (list 20 principal) (list CONTRACT-OWNER))

;; Data Maps
(define-map regions
  { region-id: uint }
  {
    name: (string-ascii 50),
    latitude: int,
    longitude: int,
    active: bool
  }
)

(define-map yield-data
  { region-id: uint, timestamp: uint }
  {
    ndvi: uint,
    rainfall: uint,
    temperature: uint,
    yield-index: uint,
    reporter: principal,
    verified: bool
  }
)

(define-map latest-indices
  { region-id: uint }
  {
    yield-index: uint,
    timestamp: uint
  }
)

(define-map region-weights
  { region-id: uint }
  {
    ndvi-weight: uint,
    rainfall-weight: uint,
    temperature-weight: uint
  }
)

;; Private Functions
(define-private (is-oracle-operator (sender principal))
  (is-some (index-of (var-get oracle-operators) sender))
)

(define-private (calculate-yield-index (ndvi uint) (rainfall uint) (temperature uint) (region-id uint))
  (let
    (
      (weights (default-to
        { ndvi-weight: u4000, rainfall-weight: u3000, temperature-weight: u3000 }
        (map-get? region-weights { region-id: region-id })
      ))
      (normalized-ndvi (/ (* ndvi SCALE-FACTOR) MAX-NDVI))
      (normalized-rainfall (/ (* rainfall SCALE-FACTOR) MAX-RAINFALL))
      (temp-score (if (and (>= temperature u20000) (<= temperature u30000))
        SCALE-FACTOR
        (if (< temperature u20000)
          (/ (* (- temperature MIN-TEMPERATURE) SCALE-FACTOR) u5000)
          (/ (* (- MAX-TEMPERATURE temperature) SCALE-FACTOR) u5000)
        )
      ))
      (weighted-ndvi (/ (* normalized-ndvi (get ndvi-weight weights)) SCALE-FACTOR))
      (weighted-rainfall (/ (* normalized-rainfall (get rainfall-weight weights)) SCALE-FACTOR))
      (weighted-temp (/ (* temp-score (get temperature-weight weights)) SCALE-FACTOR))
    )
    (+ (+ weighted-ndvi weighted-rainfall) weighted-temp)
  )
)

(define-private (validate-data-range (ndvi uint) (rainfall uint) (temperature uint))
  (and
    (and (>= ndvi MIN-NDVI) (<= ndvi MAX-NDVI))
    (and (>= rainfall MIN-RAINFALL) (<= rainfall MAX-RAINFALL))
    (and (>= temperature MIN-TEMPERATURE) (<= temperature MAX-TEMPERATURE))
  )
)

;; Public Functions

;; Register a new agricultural region
(define-public (register-region (name (string-ascii 50)) (lat int) (lon int))
  (let
    (
      (region-id (var-get next-region-id))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? regions { region-id: region-id })) ERR-ALREADY-EXISTS)
    (map-set regions
      { region-id: region-id }
      {
        name: name,
        latitude: lat,
        longitude: lon,
        active: true
      }
    )
    (map-set region-weights
      { region-id: region-id }
      {
        ndvi-weight: u4000,
        rainfall-weight: u3000,
        temperature-weight: u3000
      }
    )
    (var-set next-region-id (+ region-id u1))
    (ok region-id)
  )
)

;; Submit yield data for a region
(define-public (submit-yield-data (region-id uint) (ndvi uint) (rainfall uint) (temperature uint))
  (let
    (
      (timestamp stacks-block-height)
      (yield-index (calculate-yield-index ndvi rainfall temperature region-id))
    )
    (asserts! (is-oracle-operator tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? regions { region-id: region-id })) ERR-REGION-NOT-FOUND)
    (asserts! (validate-data-range ndvi rainfall temperature) ERR-INVALID-DATA)
    (map-set yield-data
      { region-id: region-id, timestamp: timestamp }
      {
        ndvi: ndvi,
        rainfall: rainfall,
        temperature: temperature,
        yield-index: yield-index,
        reporter: tx-sender,
        verified: true
      }
    )
    (map-set latest-indices
      { region-id: region-id }
      {
        yield-index: yield-index,
        timestamp: timestamp
      }
    )
    (ok yield-index)
  )
)

;; Add a new oracle operator
(define-public (add-oracle-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set oracle-operators (unwrap! (as-max-len? (append (var-get oracle-operators) operator) u20) ERR-INVALID-DATA))
    (ok true)
  )
)

;; Update region weights for yield calculation
(define-public (update-region-weights (region-id uint) (ndvi-weight uint) (rainfall-weight uint) (temp-weight uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? regions { region-id: region-id })) ERR-REGION-NOT-FOUND)
    (asserts! (is-eq (+ (+ ndvi-weight rainfall-weight) temp-weight) u10000) ERR-INVALID-DATA)
    (ok (map-set region-weights
      { region-id: region-id }
      {
        ndvi-weight: ndvi-weight,
        rainfall-weight: rainfall-weight,
        temperature-weight: temp-weight
      }
    ))
  )
)

;; Deactivate a region
(define-public (deactivate-region (region-id uint))
  (let
    (
      (region (unwrap! (map-get? regions { region-id: region-id }) ERR-REGION-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-set regions
      { region-id: region-id }
      (merge region { active: false })
    ))
  )
)

;; Read-only Functions

;; Get latest yield index for a region
(define-read-only (get-latest-yield-index (region-id uint))
  (map-get? latest-indices { region-id: region-id })
)

;; Get historical yield data
(define-read-only (get-yield-data (region-id uint) (timestamp uint))
  (map-get? yield-data { region-id: region-id, timestamp: timestamp })
)

;; Get region information
(define-read-only (get-region-info (region-id uint))
  (map-get? regions { region-id: region-id })
)

;; Get region weights
(define-read-only (get-region-weights (region-id uint))
  (map-get? region-weights { region-id: region-id })
)

;; Check if address is an oracle operator
(define-read-only (is-operator (address principal))
  (is-oracle-operator address)
)

;; Get total number of regions
(define-read-only (get-region-count)
  (ok (- (var-get next-region-id) u1))
)

;; title: yield-index-oracle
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

