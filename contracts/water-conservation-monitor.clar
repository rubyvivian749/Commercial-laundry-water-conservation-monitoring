;; Water Conservation Monitor
;; Track water consumption, optimize equipment settings, identify leaks,
;; implement conservation measures, and reduce operating costs

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_EQUIPMENT_NOT_FOUND (err u101))
(define-constant ERR_INVALID_READING (err u102))
(define-constant ERR_LEAK_NOT_FOUND (err u103))
(define-constant ERR_MEASURE_NOT_FOUND (err u104))
(define-constant ERR_INVALID_THRESHOLD (err u105))

;; Leak detection threshold (10% increase)
(define-constant LEAK_THRESHOLD_PERCENT u10)

;; Data Variables
(define-data-var equipment-id-nonce uint u0)
(define-data-var reading-id-nonce uint u0)
(define-data-var leak-id-nonce uint u0)
(define-data-var measure-id-nonce uint u0)
(define-data-var total-water-consumption uint u0)
(define-data-var total-water-saved uint u0)

;; Data Maps

;; Equipment registry
(define-map equipment
  { equipment-id: uint }
  {
    equipment-type: (string-ascii 50),
    capacity: uint,
    location: (string-ascii 100),
    installation-date: uint,
    baseline-usage: uint,
    current-threshold: uint,
    is-active: bool,
    last-maintenance: (optional uint)
  }
)

;; Water usage readings
(define-map usage-readings
  { reading-id: uint }
  {
    equipment-id: uint,
    reading-date: uint,
    water-consumed: uint,
    cycle-count: uint,
    recorded-by: principal,
    notes: (optional (string-ascii 200))
  }
)

;; Leak incidents
(define-map leaks
  { leak-id: uint }
  {
    equipment-id: uint,
    detection-date: uint,
    detected-by: principal,
    severity: (string-ascii 20),
    resolved: bool,
    resolution-date: (optional uint),
    water-wasted: uint
  }
)

;; Conservation measures
(define-map conservation-measures
  { measure-id: uint }
  {
    measure-type: (string-ascii 100),
    implementation-date: uint,
    target-equipment: (optional uint),
    expected-savings: uint,
    actual-savings: uint,
    cost: uint,
    implemented-by: principal
  }
)

;; Operator authorization
(define-map authorized-operators
  { operator: principal }
  { authorized: bool, role: (string-ascii 30) }
)

;; Private Functions

(define-private (is-authorized (operator principal))
  (default-to false
    (get authorized (map-get? authorized-operators { operator: operator }))
  )
)

(define-private (calculate-variance (current uint) (baseline uint))
  (if (> current baseline)
    (/ (* (- current baseline) u100) baseline)
    u0
  )
)

;; Public Functions

;; Initialize contract
(define-public (initialize)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (ok (map-set authorized-operators
      { operator: CONTRACT_OWNER }
      { authorized: true, role: "administrator" }
    ))
  )
)

;; Authorize operator
(define-public (authorize-operator (operator principal) (role (string-ascii 30)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (ok (map-set authorized-operators
      { operator: operator }
      { authorized: true, role: role }
    ))
  )
)

;; Register equipment
(define-public (register-equipment
    (equipment-type (string-ascii 50))
    (capacity uint)
    (location (string-ascii 100))
    (baseline-usage uint)
    (threshold uint)
  )
  (let
    (
      (new-equipment-id (+ (var-get equipment-id-nonce) u1))
    )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> capacity u0) ERR_INVALID_READING)
    
    (map-set equipment
      { equipment-id: new-equipment-id }
      {
        equipment-type: equipment-type,
        capacity: capacity,
        location: location,
        installation-date: block-height,
        baseline-usage: baseline-usage,
        current-threshold: threshold,
        is-active: true,
        last-maintenance: none
      }
    )
    
    (var-set equipment-id-nonce new-equipment-id)
    (ok new-equipment-id)
  )
)

;; Record water usage
(define-public (record-usage
    (equipment-id uint)
    (water-consumed uint)
    (cycle-count uint)
    (notes (optional (string-ascii 200)))
  )
  (let
    (
      (equip (unwrap! (map-get? equipment { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
      (new-reading-id (+ (var-get reading-id-nonce) u1))
      (variance (calculate-variance water-consumed (get baseline-usage equip)))
    )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get is-active equip) ERR_EQUIPMENT_NOT_FOUND)
    
    (map-set usage-readings
      { reading-id: new-reading-id }
      {
        equipment-id: equipment-id,
        reading-date: block-height,
        water-consumed: water-consumed,
        cycle-count: cycle-count,
        recorded-by: tx-sender,
        notes: notes
      }
    )
    
    (var-set reading-id-nonce new-reading-id)
    (var-set total-water-consumption (+ (var-get total-water-consumption) water-consumed))
    
    ;; Auto-detect potential leak
    (if (>= variance LEAK_THRESHOLD_PERCENT)
      (begin
        (try! (report-leak equipment-id "high" water-consumed))
        (ok new-reading-id)
      )
      (ok new-reading-id)
    )
  )
)

;; Report leak
(define-public (report-leak
    (equipment-id uint)
    (severity (string-ascii 20))
    (water-wasted uint)
  )
  (let
    (
      (equip (unwrap! (map-get? equipment { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
      (new-leak-id (+ (var-get leak-id-nonce) u1))
    )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    
    (map-set leaks
      { leak-id: new-leak-id }
      {
        equipment-id: equipment-id,
        detection-date: block-height,
        detected-by: tx-sender,
        severity: severity,
        resolved: false,
        resolution-date: none,
        water-wasted: water-wasted
      }
    )
    
    (var-set leak-id-nonce new-leak-id)
    (ok new-leak-id)
  )
)

;; Resolve leak
(define-public (resolve-leak (leak-id uint))
  (let
    (
      (leak (unwrap! (map-get? leaks { leak-id: leak-id }) ERR_LEAK_NOT_FOUND))
    )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (get resolved leak)) ERR_LEAK_NOT_FOUND)
    
    (map-set leaks
      { leak-id: leak-id }
      (merge leak {
        resolved: true,
        resolution-date: (some block-height)
      })
    )
    
    (ok true)
  )
)

;; Implement conservation measure
(define-public (implement-conservation-measure
    (measure-type (string-ascii 100))
    (target-equipment (optional uint))
    (expected-savings uint)
    (cost uint)
  )
  (let
    (
      (new-measure-id (+ (var-get measure-id-nonce) u1))
    )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    
    (map-set conservation-measures
      { measure-id: new-measure-id }
      {
        measure-type: measure-type,
        implementation-date: block-height,
        target-equipment: target-equipment,
        expected-savings: expected-savings,
        actual-savings: u0,
        cost: cost,
        implemented-by: tx-sender
      }
    )
    
    (var-set measure-id-nonce new-measure-id)
    (ok new-measure-id)
  )
)

;; Update measure savings
(define-public (update-measure-savings
    (measure-id uint)
    (actual-savings uint)
  )
  (let
    (
      (measure (unwrap! (map-get? conservation-measures { measure-id: measure-id }) ERR_MEASURE_NOT_FOUND))
    )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    
    (map-set conservation-measures
      { measure-id: measure-id }
      (merge measure { actual-savings: actual-savings })
    )
    
    (var-set total-water-saved (+ (var-get total-water-saved) actual-savings))
    (ok true)
  )
)

;; Update equipment settings
(define-public (update-equipment-threshold
    (equipment-id uint)
    (new-threshold uint)
  )
  (let
    (
      (equip (unwrap! (map-get? equipment { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
    )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> new-threshold u0) ERR_INVALID_THRESHOLD)
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equip { current-threshold: new-threshold })
    )
    
    (ok true)
  )
)

;; Record maintenance
(define-public (record-maintenance (equipment-id uint))
  (let
    (
      (equip (unwrap! (map-get? equipment { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
    )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equip { last-maintenance: (some block-height) })
    )
    
    (ok true)
  )
)

;; Read-Only Functions

(define-read-only (get-equipment-details (equipment-id uint))
  (map-get? equipment { equipment-id: equipment-id })
)

(define-read-only (get-usage-reading (reading-id uint))
  (map-get? usage-readings { reading-id: reading-id })
)

(define-read-only (get-leak-details (leak-id uint))
  (map-get? leaks { leak-id: leak-id })
)

(define-read-only (get-measure-details (measure-id uint))
  (map-get? conservation-measures { measure-id: measure-id })
)

(define-read-only (get-total-consumption)
  (ok (var-get total-water-consumption))
)

(define-read-only (get-total-savings)
  (ok (var-get total-water-saved))
)

(define-read-only (calculate-efficiency-improvement)
  (let
    (
      (consumption (var-get total-water-consumption))
      (saved (var-get total-water-saved))
    )
    (if (> consumption u0)
      (ok (/ (* saved u100) consumption))
      (ok u0)
    )
  )
)

(define-read-only (check-operator-authorization (operator principal))
  (ok (is-authorized operator))
)

(define-read-only (get-operator-details (operator principal))
  (map-get? authorized-operators { operator: operator })
)

