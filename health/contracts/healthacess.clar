;; healthcare-access-initiative.clar - Secure healthcare fund distribution system
;; Enhanced with provider verification, treatment tracking, and patient privacy

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_STATE (err u102))
(define-constant ERR_INSUFFICIENT_FUNDS (err u103))
(define-constant ERR_INVALID_INPUT (err u104))
(define-constant ERR_DUPLICATE_ENTRY (err u105))
(define-constant ERR_AMOUNT_EXCEEDS_LIMIT (err u106))
(define-constant ERR_PROVIDER_NOT_VERIFIED (err u107))

;; Constants
(define-constant PROVIDER_TYPES {clinic: u1, hospital: u2, pharmacy: u3, auditor: u4})
(define-constant INITIATIVE_STATUS {active: u1, paused: u2, concluded: u3})
(define-constant MAX_TREATMENT_COST u750000000) ;; 750 million STX max per treatment
(define-constant ZERO_ADDRESS 'SP000000000000000000002Q6VF78)

;; Data variables
(define-data-var initiative-director principal tx-sender)
(define-data-var initiative-counter uint u0)
(define-data-var total-treatments-funded uint u0)
(define-data-var total-patients-served uint u0)

;; Data maps
(define-map healthcare-providers principal {
  provider-type: uint,
  verified: bool,
  name: (string-utf8 50),
  licensed: bool,
  created-at: uint
})

(define-map healthcare-initiatives uint {
  name: (string-utf8 50),
  coordinator: principal,
  total-budget: uint,
  allocated-budget: uint,
  spent-amount: uint,
  status: uint,
  treatment-focus: (string-utf8 50),
  created-at: uint,
  updated-at: uint
})

(define-map patient-records {initiative-id: uint, patient-id: (string-utf8 30)} {
  provider: principal,
  treatment-type: (string-utf8 50),
  approved-cost: uint,
  paid-amount: uint,
  verified: bool,
  created-at: uint
})

(define-map treatment-payments {initiative-id: uint, payment-id: uint} {
  patient-id: (string-utf8 30),
  provider: principal,
  amount: uint,
  timestamp: uint
})

(define-data-var payment-counter uint u0)

;; Read-only functions
(define-read-only (get-provider (provider principal))
  (map-get? healthcare-providers provider))

(define-read-only (get-initiative (initiative-id uint))
  (map-get? healthcare-initiatives initiative-id))

(define-read-only (get-patient-record (initiative-id uint) (patient-id (string-utf8 30)))
  (map-get? patient-records {initiative-id: initiative-id, patient-id: patient-id}))

(define-read-only (get-total-treatments-funded)
  (var-get total-treatments-funded))

(define-read-only (get-total-patients-served)
  (var-get total-patients-served))

;; Helper functions
(define-private (is-director)
  (is-eq tx-sender (var-get initiative-director)))

(define-private (is-verified-provider)
  (match (get-provider tx-sender)
    provider (and (get verified provider) (get licensed provider))
    false))

(define-private (validate-string-50 (input (string-utf8 50)))
  (and (> (len input) u0) (<= (len input) u50)))

(define-private (validate-string-30 (input (string-utf8 30)))
  (and (> (len input) u0) (<= (len input) u30)))

(define-private (validate-principal-address (input principal))
  (not (is-eq input ZERO_ADDRESS)))

(define-private (validate-amount (amount uint))
  (and (> amount u0) (<= amount MAX_TREATMENT_COST)))

;; Public functions
(define-public (register-healthcare-provider (provider-type uint) (name (string-utf8 50)))
  (begin
    (asserts! (and (>= provider-type (get clinic PROVIDER_TYPES))
                   (<= provider-type (get auditor PROVIDER_TYPES)))
              ERR_UNAUTHORIZED)
    (asserts! (validate-string-50 name) ERR_INVALID_INPUT)
    (asserts! (is-none (get-provider tx-sender)) ERR_DUPLICATE_ENTRY)
    (map-set healthcare-providers tx-sender {
      provider-type: provider-type,
      verified: false,
      name: name,
      licensed: false,
      created-at: stacks-block-height
    })
    (ok true)))

(define-public (create-healthcare-initiative (name (string-utf8 50)) (budget uint) (treatment-focus (string-utf8 50)))
  (begin
    (asserts! (is-verified-provider) ERR_UNAUTHORIZED)
    (asserts! (validate-string-50 name) ERR_INVALID_INPUT)
    (asserts! (validate-amount budget) ERR_INVALID_INPUT)
    (asserts! (validate-string-50 treatment-focus) ERR_INVALID_INPUT)
    (let ((initiative-id (+ (var-get initiative-counter) u1)))
      (var-set initiative-counter initiative-id)
      (map-set healthcare-initiatives initiative-id {
        name: name,
        coordinator: tx-sender,
        total-budget: budget,
        allocated-budget: u0,
        spent-amount: u0,
        status: (get active INITIATIVE_STATUS),
        treatment-focus: treatment-focus,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      })
      (ok initiative-id))))

(define-public (allocate-healthcare-funds (initiative-id uint) (amount uint))
  (let ((initiative (unwrap! (get-initiative initiative-id) ERR_NOT_FOUND)))
    (asserts! (is-eq (get status initiative) (get active INITIATIVE_STATUS)) ERR_INVALID_STATE)
    (asserts! (validate-amount amount) ERR_INVALID_INPUT)
    (asserts! (<= (+ (get allocated-budget initiative) amount) (get total-budget initiative)) ERR_AMOUNT_EXCEEDS_LIMIT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (map-set healthcare-initiatives initiative-id (merge initiative {
      allocated-budget: (+ (get allocated-budget initiative) amount),
      updated-at: stacks-block-height
    }))
    (ok true)))

(define-public (register-patient-treatment 
                (initiative-id uint)
                (patient-id (string-utf8 30))
                (treatment-type (string-utf8 50))
                (approved-cost uint))
  (let ((initiative (unwrap! (get-initiative initiative-id) ERR_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get coordinator initiative)) ERR_UNAUTHORIZED)
    (asserts! (validate-string-30 patient-id) ERR_INVALID_INPUT)
    (asserts! (validate-string-50 treatment-type) ERR_INVALID_INPUT)
    (asserts! (validate-amount approved-cost) ERR_INVALID_INPUT)
    (asserts! (<= (+ (get spent-amount initiative) approved-cost) (get allocated-budget initiative)) ERR_INSUFFICIENT_FUNDS)
    (asserts! (is-none (get-patient-record initiative-id patient-id)) ERR_DUPLICATE_ENTRY)
    (map-set patient-records {initiative-id: initiative-id, patient-id: patient-id} {
      provider: tx-sender,
      treatment-type: treatment-type,
      approved-cost: approved-cost,
      paid-amount: u0,
      verified: false,
      created-at: stacks-block-height
    })
    (var-set total-patients-served (+ (var-get total-patients-served) u1))
    (ok true)))

(define-public (process-treatment-payment 
                (initiative-id uint)
                (patient-id (string-utf8 30))
                (payment-amount uint))
  (let ((initiative (unwrap! (get-initiative initiative-id) ERR_NOT_FOUND))
        (patient (unwrap! (get-patient-record initiative-id patient-id) ERR_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get coordinator initiative)) ERR_UNAUTHORIZED)
    (asserts! (is-verified-provider) ERR_PROVIDER_NOT_VERIFIED)
    (asserts! (is-eq (get status initiative) (get active INITIATIVE_STATUS)) ERR_INVALID_STATE)
    (asserts! (validate-amount payment-amount) ERR_INVALID_INPUT)
    (asserts! (<= payment-amount (- (get approved-cost patient) (get paid-amount patient))) ERR_INSUFFICIENT_FUNDS)
    
    ;; Update patient record
    (map-set patient-records {initiative-id: initiative-id, patient-id: patient-id}
      (merge patient {paid-amount: (+ (get paid-amount patient) payment-amount)}))
    
    ;; Update initiative record
    (map-set healthcare-initiatives initiative-id
      (merge initiative {
        spent-amount: (+ (get spent-amount initiative) payment-amount),
        updated-at: stacks-block-height
      }))
    
    ;; Log payment
    (let ((payment-id (+ (var-get payment-counter) u1)))
      (var-set payment-counter payment-id)
      (map-set treatment-payments {initiative-id: initiative-id, payment-id: payment-id} {
        patient-id: patient-id,
        provider: (get provider patient),
        amount: payment-amount,
        timestamp: stacks-block-height
      })
      (var-set total-treatments-funded (+ (var-get total-treatments-funded) u1))
      (ok true))))

(define-public (conclude-healthcare-initiative (initiative-id uint))
  (let ((initiative (unwrap! (get-initiative initiative-id) ERR_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get coordinator initiative)) ERR_UNAUTHORIZED)
    (map-set healthcare-initiatives initiative-id
      (merge initiative {
        status: (get concluded INITIATIVE_STATUS),
        updated-at: stacks-block-height
      }))
    (ok true)))

;; Admin functions
(define-public (verify-healthcare-provider (provider principal))
  (begin
    (asserts! (is-director) ERR_UNAUTHORIZED)
    (asserts! (validate-principal-address provider) ERR_INVALID_INPUT)
    (let ((provider-data (unwrap! (get-provider provider) ERR_NOT_FOUND)))
      (map-set healthcare-providers provider (merge provider-data {verified: true}))
      (ok true))))

(define-public (license-healthcare-provider (provider principal))
  (begin
    (asserts! (is-director) ERR_UNAUTHORIZED)
    (asserts! (validate-principal-address provider) ERR_INVALID_INPUT)
    (let ((provider-data (unwrap! (get-provider provider) ERR_NOT_FOUND)))
      (asserts! (get verified provider-data) ERR_INVALID_STATE)
      (map-set healthcare-providers provider (merge provider-data {licensed: true}))
      (ok true))))

(define-public (transfer-initiative-director (new-director principal))
  (begin
    (asserts! (is-director) ERR_UNAUTHORIZED)
    (asserts! (validate-principal-address new-director) ERR_INVALID_INPUT)
    (var-set initiative-director new-director)
    (ok true)))
