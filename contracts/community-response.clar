;; Community Response Contract - SOSToken System
;; Manages helper registration, response coordination, and token rewards

;; ================================
;; CONSTANTS & ERROR CODES
;; ================================

(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-already-exists (err u204))
(define-constant err-insufficient-balance (err u205))
(define-constant err-response-closed (err u206))
(define-constant err-invalid-rating (err u207))
(define-constant err-self-rating (err u208))

;; Token constants
(define-constant token-name "SOSToken")
(define-constant token-symbol "SOS")
(define-constant token-decimals u6)
(define-constant initial-supply u10000000000000) ;; 10M SOS tokens

;; Reward amounts (in micro-tokens)
(define-constant base-response-reward u5000000)     ;; 5 SOS
(define-constant critical-response-bonus u10000000) ;; 10 SOS
(define-constant first-responder-bonus u3000000)   ;; 3 SOS
(define-constant verification-reward u1000000)     ;; 1 SOS

;; Helper skill categories
(define-constant skill-medical u1)
(define-constant skill-technical u2)
(define-constant skill-rescue u3)
(define-constant skill-transportation u4)
(define-constant skill-communication u5)
(define-constant skill-general u6)

;; Response status
(define-constant response-offered u1)
(define-constant response-accepted u2)
(define-constant response-in-progress u3)
(define-constant response-completed u4)
(define-constant response-cancelled u5)

;; Rating system
(define-constant rating-excellent u5)
(define-constant rating-good u4)
(define-constant rating-average u3)
(define-constant rating-poor u2)
(define-constant rating-unacceptable u1)

;; ================================
;; DATA STRUCTURES
;; ================================

;; Token balances
(define-map token-balances
  principal
  uint
)

;; Helper registration and profiles
(define-map community-helpers
  principal
  {
    display-name: (string-ascii 100),
    location-lat: int,
    location-lng: int,
    service-radius: uint,
    primary-skill: uint,
    secondary-skills: (list 5 uint),
    availability-status: bool,
    total-responses: uint,
    successful-responses: uint,
    average-rating: uint,
    reputation-score: uint,
    joined-at: uint,
    last-active: uint
  }
)

;; Emergency response offers and assignments
(define-map emergency-responses
  {emergency-id: uint, helper: principal}
  {
    response-type: uint,
    offered-at: uint,
    accepted-at: (optional uint),
    completed-at: (optional uint),
    status: uint,
    estimated-arrival: uint,
    actual-arrival: (optional uint),
    assistance-provided: (string-ascii 300),
    resources-brought: (string-ascii 200)
  }
)

;; Response ratings and feedback
(define-map response-ratings
  {emergency-id: uint, helper: principal, rater: principal}
  {
    rating: uint,
    feedback: (string-ascii 400),
    professionalism: uint,
    timeliness: uint,
    effectiveness: uint,
    rated-at: uint
  }
)

;; Helper certifications and verifications
(define-map helper-certifications
  {helper: principal, cert-id: uint}
  {
    certification-type: (string-ascii 100),
    issued-by: (string-ascii 150),
    valid-until: uint,
    verified: bool,
    verification-date: (optional uint)
  }
)

;; Trust network connections
(define-map trust-network
  {helper: principal, trusted-by: principal}
  {
    trust-level: uint,
    established-at: uint,
    interaction-count: uint,
    last-interaction: uint
  }
)

;; Token transaction history
(define-map reward-history
  principal
  {
    total-earned: uint,
    total-spent: uint,
    response-rewards: uint,
    bonus-rewards: uint,
    last-reward: uint
  }
)

;; ================================
;; DATA VARIABLES
;; ================================

(define-data-var total-supply uint initial-supply)
(define-data-var total-helpers uint u0)
(define-data-var total-responses uint u0)
(define-data-var reward-pool uint u0)
(define-data-var system-active bool true)
(define-data-var next-cert-id uint u1)

;; ================================
;; PRIVATE FUNCTIONS
;; ================================

;; Calculate distance between two points (simplified)
(define-private (calculate-distance (lat1 int) (lng1 int) (lat2 int) (lng2 int))
  (let (
    (lat-diff (if (> lat1 lat2) (- lat1 lat2) (- lat2 lat1)))
    (lng-diff (if (> lng1 lng2) (- lng1 lng2) (- lng2 lng1)))
  )
    (+ lat-diff lng-diff) ;; Simplified distance calculation
  )
)

;; Check if helper is within service radius
(define-private (is-helper-available (helper principal) (emergency-lat int) (emergency-lng int))
  (match (map-get? community-helpers helper)
    helper-data
      (let (
        (distance (calculate-distance
          (get location-lat helper-data)
          (get location-lng helper-data)
          emergency-lat
          emergency-lng
        ))
        (service-radius (get service-radius helper-data))
      )
        (and
          (get availability-status helper-data)
          (<= distance (to-int service-radius))
        )
      )
    false
  )
)

;; Update helper reputation based on rating
(define-private (update-helper-reputation (helper principal) (rating uint))
  (match (map-get? community-helpers helper)
    helper-data
      (let (
        (current-total (* (get average-rating helper-data) (get total-responses helper-data)))
        (new-total (+ current-total rating))
        (new-count (+ (get total-responses helper-data) u1))
        (new-average (/ new-total new-count))
        (reputation-bonus (if (> rating u3) (* (- rating u3) u10) u0))
      )
        (map-set community-helpers helper
          (merge helper-data {
            total-responses: new-count,
            successful-responses: (if (> rating u2) (+ (get successful-responses helper-data) u1) (get successful-responses helper-data)),
            average-rating: new-average,
            reputation-score: (+ (get reputation-score helper-data) reputation-bonus),
            last-active: stacks-block-height
          })
        )
      )
    false
  )
)

;; Validate skill type
(define-private (is-valid-skill (skill uint))
  (and (>= skill skill-medical) (<= skill skill-general))
)

;; Mint tokens (internal function)
(define-private (mint-tokens (recipient principal) (amount uint))
  (let ((current-balance (default-to u0 (map-get? token-balances recipient))))
    (map-set token-balances recipient (+ current-balance amount))
    (var-set total-supply (+ (var-get total-supply) amount))
    (ok amount)
  )
)

;; ================================
;; TOKEN FUNCTIONS
;; ================================

;; Get token balance
(define-read-only (get-balance (account principal))
  (default-to u0 (map-get? token-balances account))
)

;; Get token info
(define-read-only (get-token-info)
  {
    name: token-name,
    symbol: token-symbol,
    decimals: token-decimals,
    total-supply: (var-get total-supply)
  }
)

;; Transfer tokens
(define-public (transfer (recipient principal) (amount uint))
  (let (
    (sender-balance (get-balance tx-sender))
    (recipient-balance (get-balance recipient))
  )
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-input)
    
    (map-set token-balances tx-sender (- sender-balance amount))
    (map-set token-balances recipient (+ recipient-balance amount))
    (ok true)
  )
)

;; ================================
;; HELPER REGISTRATION
;; ================================

;; Register as community helper
(define-public (register-helper
  (display-name (string-ascii 100))
  (location-lat int)
  (location-lng int)
  (service-radius uint)
  (primary-skill uint)
  (secondary-skills (list 5 uint))
)
  (begin
    (asserts! (var-get system-active) err-unauthorized)
    (asserts! (is-none (map-get? community-helpers tx-sender)) err-already-exists)
    (asserts! (> (len display-name) u0) err-invalid-input)
    (asserts! (is-valid-skill primary-skill) err-invalid-input)
    (asserts! (> service-radius u0) err-invalid-input)
    
    (map-set community-helpers tx-sender {
      display-name: display-name,
      location-lat: location-lat,
      location-lng: location-lng,
      service-radius: service-radius,
      primary-skill: primary-skill,
      secondary-skills: secondary-skills,
      availability-status: true,
      total-responses: u0,
      successful-responses: u0,
      average-rating: u0,
      reputation-score: u100, ;; Starting reputation
      joined-at: stacks-block-height,
      last-active: stacks-block-height
    })
    
    ;; Give initial token bonus
    (unwrap-panic (mint-tokens tx-sender u1000000)) ;; 1 SOS welcome bonus
    
    (var-set total-helpers (+ (var-get total-helpers) u1))
    (ok true)
  )
)

;; Update helper availability
(define-public (set-availability (available bool))
  (let ((helper-data (unwrap! (map-get? community-helpers tx-sender) err-not-found)))
    (map-set community-helpers tx-sender
      (merge helper-data {
        availability-status: available,
        last-active: stacks-block-height
      })
    )
    (ok available)
  )
)

;; Update helper location
(define-public (update-location (new-lat int) (new-lng int))
  (let ((helper-data (unwrap! (map-get? community-helpers tx-sender) err-not-found)))
    (map-set community-helpers tx-sender
      (merge helper-data {
        location-lat: new-lat,
        location-lng: new-lng,
        last-active: stacks-block-height
      })
    )
    (ok true)
  )
)

;; ================================
;; EMERGENCY RESPONSE
;; ================================

;; Offer help for an emergency
(define-public (offer-help
  (emergency-id uint)
  (response-type uint)
  (estimated-arrival uint)
  (assistance-description (string-ascii 300))
  (resources-available (string-ascii 200))
)
  (let ((helper-data (unwrap! (map-get? community-helpers tx-sender) err-not-found)))
    (asserts! (var-get system-active) err-unauthorized)
    (asserts! (get availability-status helper-data) err-unauthorized)
    (asserts! (is-none (map-get? emergency-responses {emergency-id: emergency-id, helper: tx-sender})) err-already-exists)
    
    (map-set emergency-responses {emergency-id: emergency-id, helper: tx-sender} {
      response-type: response-type,
      offered-at: stacks-block-height,
      accepted-at: none,
      completed-at: none,
      status: response-offered,
      estimated-arrival: estimated-arrival,
      actual-arrival: none,
      assistance-provided: assistance-description,
      resources-brought: resources-available
    })
    
    (var-set total-responses (+ (var-get total-responses) u1))
    (ok true)
  )
)

;; Accept help offer (called by emergency requester)
(define-public (accept-help (emergency-id uint) (helper principal))
  (let (
    (response (unwrap! (map-get? emergency-responses {emergency-id: emergency-id, helper: helper}) err-not-found))
  )
    (asserts! (var-get system-active) err-unauthorized)
    (asserts! (is-eq (get status response) response-offered) err-response-closed)
    
    (map-set emergency-responses {emergency-id: emergency-id, helper: helper}
      (merge response {
        status: response-accepted,
        accepted-at: (some stacks-block-height)
      })
    )
    (ok true)
  )
)

;; Mark help as completed
(define-public (complete-help
  (emergency-id uint)
  (actual-arrival uint)
  (assistance-summary (string-ascii 300))
)
  (let (
    (response (unwrap! (map-get? emergency-responses {emergency-id: emergency-id, helper: tx-sender}) err-not-found))
  )
    (asserts! (var-get system-active) err-unauthorized)
    (asserts! (is-eq (get status response) response-accepted) err-response-closed)
    
    (map-set emergency-responses {emergency-id: emergency-id, helper: tx-sender}
      (merge response {
        status: response-completed,
        completed-at: (some stacks-block-height),
        actual-arrival: (some actual-arrival),
        assistance-provided: assistance-summary
      })
    )
    
    ;; Distribute base reward
    (unwrap-panic (distribute-response-reward tx-sender emergency-id))
    (ok true)
  )
)

;; ================================
;; REWARD SYSTEM
;; ================================

;; Distribute rewards for emergency response
(define-public (distribute-response-reward (helper principal) (emergency-id uint))
  (let (
    (response (unwrap! (map-get? emergency-responses {emergency-id: emergency-id, helper: helper}) err-not-found))
    (current-history (default-to
      {total-earned: u0, total-spent: u0, response-rewards: u0, bonus-rewards: u0, last-reward: u0}
      (map-get? reward-history helper)
    ))
    (base-reward base-response-reward)
    ;; Additional bonuses can be added based on emergency priority, etc.
    (total-reward base-reward)
  )
    (asserts! (is-eq (get status response) response-completed) err-response-closed)
    
    ;; Mint and distribute reward tokens
    (unwrap-panic (mint-tokens helper total-reward))
    
    ;; Update reward history
    (map-set reward-history helper
      (merge current-history {
        total-earned: (+ (get total-earned current-history) total-reward),
        response-rewards: (+ (get response-rewards current-history) total-reward),
        last-reward: stacks-block-height
      })
    )
    
    (var-set reward-pool (+ (var-get reward-pool) total-reward))
    (ok total-reward)
  )
)

;; ================================
;; RATING & TRUST SYSTEM
;; ================================

;; Rate helper performance
(define-public (rate-helper
  (emergency-id uint)
  (helper principal)
  (overall-rating uint)
  (professionalism uint)
  (timeliness uint)
  (effectiveness uint)
  (feedback (string-ascii 400))
)
  (begin
    (asserts! (var-get system-active) err-unauthorized)
    (asserts! (not (is-eq tx-sender helper)) err-self-rating)
    (asserts! (and (>= overall-rating rating-unacceptable) (<= overall-rating rating-excellent)) err-invalid-rating)
    (asserts! (is-some (map-get? emergency-responses {emergency-id: emergency-id, helper: helper})) err-not-found)
    
    (map-set response-ratings {emergency-id: emergency-id, helper: helper, rater: tx-sender} {
      rating: overall-rating,
      feedback: feedback,
      professionalism: professionalism,
      timeliness: timeliness,
      effectiveness: effectiveness,
      rated-at: stacks-block-height
    })
    
    ;; Update helper reputation
    (update-helper-reputation helper overall-rating)
    
    ;; Give small reward to rater for providing feedback
    (unwrap-panic (mint-tokens tx-sender verification-reward))
    
    (ok true)
  )
)

;; Establish trust relationship
(define-public (establish-trust (helper principal) (trust-level uint))
  (begin
    (asserts! (var-get system-active) err-unauthorized)
    (asserts! (not (is-eq tx-sender helper)) err-self-rating)
    (asserts! (and (>= trust-level u1) (<= trust-level u5)) err-invalid-input)
    (asserts! (is-some (map-get? community-helpers helper)) err-not-found)
    
    (let (
      (existing-trust (map-get? trust-network {helper: helper, trusted-by: tx-sender}))
    )
      (match existing-trust
        current-trust
          (map-set trust-network {helper: helper, trusted-by: tx-sender}
            (merge current-trust {
              trust-level: trust-level,
              interaction-count: (+ (get interaction-count current-trust) u1),
              last-interaction: stacks-block-height
            })
          )
        (map-set trust-network {helper: helper, trusted-by: tx-sender} {
          trust-level: trust-level,
          established-at: stacks-block-height,
          interaction-count: u1,
          last-interaction: stacks-block-height
        })
      )
    )
    (ok true)
  )
)

;; ================================
;; SYSTEM ADMINISTRATION
;; ================================

;; Toggle system status (owner only)
(define-public (toggle-system)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set system-active (not (var-get system-active)))
    (ok (var-get system-active))
  )
)

;; ================================
;; READ-ONLY FUNCTIONS
;; ================================

;; Get helper profile
(define-read-only (get-helper (helper principal))
  (map-get? community-helpers helper)
)

;; Get emergency response details
(define-read-only (get-emergency-response (emergency-id uint) (helper principal))
  (map-get? emergency-responses {emergency-id: emergency-id, helper: helper})
)

;; Get response rating
(define-read-only (get-response-rating (emergency-id uint) (helper principal) (rater principal))
  (map-get? response-ratings {emergency-id: emergency-id, helper: helper, rater: rater})
)

;; Get trust relationship
(define-read-only (get-trust (helper principal) (trusted-by principal))
  (map-get? trust-network {helper: helper, trusted-by: trusted-by})
)

;; Get reward history
(define-read-only (get-reward-history (user principal))
  (map-get? reward-history user)
)

;; Get system statistics
(define-read-only (get-system-stats)
  {
    total-helpers: (var-get total-helpers),
    total-responses: (var-get total-responses),
    reward-pool: (var-get reward-pool),
    system-active: (var-get system-active)
  }
)

