;; Emergency Beacon Contract - SOSToken System
;; Manages emergency distress signals and location-based emergency broadcasting

;; ================================
;; CONSTANTS & ERROR CODES
;; ================================

(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-status (err u105))
(define-constant err-emergency-resolved (err u106))
(define-constant err-insufficient-authorization (err u107))

;; Emergency types
(define-constant emergency-medical u1)
(define-constant emergency-safety u2)
(define-constant emergency-natural-disaster u3)
(define-constant emergency-vehicle u4)
(define-constant emergency-mental-health u5)
(define-constant emergency-other u6)

;; Priority levels
(define-constant priority-low u1)
(define-constant priority-medium u2)
(define-constant priority-high u3)
(define-constant priority-critical u4)

;; Emergency status
(define-constant status-active u1)
(define-constant status-acknowledged u2)
(define-constant status-responding u3)
(define-constant status-resolved u4)
(define-constant status-cancelled u5)

;; ================================
;; DATA STRUCTURES
;; ================================

;; Emergency profiles with medical info and contacts
(define-map emergency-profiles
  principal
  {
    display-name: (string-ascii 100),
    medical-conditions: (string-ascii 300),
    emergency-contact: (string-ascii 150),
    blood-type: (string-ascii 5),
    allergies: (string-ascii 200),
    medications: (string-ascii 200),
    profile-active: bool,
    created-at: uint
  }
)

;; Emergency beacon records
(define-map emergency-beacons
  uint
  {
    sender: principal,
    emergency-type: uint,
    priority-level: uint,
    location-lat: int,
    location-lng: int,
    location-description: (string-ascii 200),
    message: (string-ascii 500),
    medical-info-needed: bool,
    responders-needed: uint,
    created-at: uint,
    status: uint,
    resolved-at: (optional uint),
    resolved-by: (optional principal)
  }
)

;; Emergency contacts network
(define-map emergency-contacts
  {user: principal, contact-id: uint}
  {
    contact-name: (string-ascii 100),
    contact-info: (string-ascii 150),
    relationship: (string-ascii 50),
    priority-level: uint,
    notify-immediately: bool
  }
)

;; Location-based emergency tracking
(define-map area-emergencies
  {lat-zone: int, lng-zone: int}
  {
    active-emergencies: uint,
    total-emergencies: uint,
    last-emergency: uint,
    high-risk-area: bool
  }
)

;; Emergency status updates
(define-map emergency-updates
  {emergency-id: uint, update-id: uint}
  {
    updater: principal,
    status-change: uint,
    update-message: (string-ascii 300),
    timestamp: uint,
    location-update: bool,
    new-lat: (optional int),
    new-lng: (optional int)
  }
)

;; ================================
;; DATA VARIABLES
;; ================================

(define-data-var next-emergency-id uint u1)
(define-data-var next-update-id uint u1)
(define-data-var total-profiles uint u0)
(define-data-var total-active-emergencies uint u0)
(define-data-var emergency-system-active bool true)

;; ================================
;; PRIVATE FUNCTIONS
;; ================================

;; Calculate location zone for area tracking
(define-private (get-location-zone (lat int) (lng int))
  {
    lat-zone: (/ lat 1000), ;; Group locations into ~1km zones
    lng-zone: (/ lng 1000)
  }
)

;; Update area emergency statistics
(define-private (update-area-stats (lat int) (lng int) (is-new-emergency bool))
  (let (
    (zone (get-location-zone lat lng))
    (current-stats (default-to
      {active-emergencies: u0, total-emergencies: u0, last-emergency: u0, high-risk-area: false}
      (map-get? area-emergencies zone)
    ))
  )
    (map-set area-emergencies zone
      (merge current-stats {
        active-emergencies: (if is-new-emergency (+ (get active-emergencies current-stats) u1) (get active-emergencies current-stats)),
        total-emergencies: (if is-new-emergency (+ (get total-emergencies current-stats) u1) (get total-emergencies current-stats)),
        last-emergency: (if is-new-emergency stacks-block-height (get last-emergency current-stats)),
        high-risk-area: (> (get total-emergencies current-stats) u10)
      })
    )
  )
)

;; Validate emergency type
(define-private (is-valid-emergency-type (emergency-type uint))
  (and (>= emergency-type emergency-medical) (<= emergency-type emergency-other))
)

;; Validate priority level
(define-private (is-valid-priority (priority uint))
  (and (>= priority priority-low) (<= priority priority-critical))
)

;; ================================
;; EMERGENCY PROFILE MANAGEMENT
;; ================================

;; Create or update emergency profile
(define-public (create-emergency-profile
  (display-name (string-ascii 100))
  (medical-conditions (string-ascii 300))
  (emergency-contact (string-ascii 150))
  (blood-type (string-ascii 5))
  (allergies (string-ascii 200))
  (medications (string-ascii 200))
)
  (begin
    (asserts! (var-get emergency-system-active) err-unauthorized)
    (asserts! (> (len display-name) u0) err-invalid-input)
    
    (let ((existing-profile (map-get? emergency-profiles tx-sender)))
      (if (is-none existing-profile)
        (var-set total-profiles (+ (var-get total-profiles) u1))
        true
      )
    )
    
    (map-set emergency-profiles tx-sender {
      display-name: display-name,
      medical-conditions: medical-conditions,
      emergency-contact: emergency-contact,
      blood-type: blood-type,
      allergies: allergies,
      medications: medications,
      profile-active: true,
      created-at: stacks-block-height
    })
    (ok true)
  )
)

;; Add emergency contact
(define-public (add-emergency-contact
  (contact-id uint)
  (contact-name (string-ascii 100))
  (contact-info (string-ascii 150))
  (relationship (string-ascii 50))
  (priority-level uint)
  (notify-immediately bool)
)
  (begin
    (asserts! (var-get emergency-system-active) err-unauthorized)
    (asserts! (is-some (map-get? emergency-profiles tx-sender)) err-not-found)
    (asserts! (is-valid-priority priority-level) err-invalid-input)
    (asserts! (> (len contact-name) u0) err-invalid-input)
    
    (map-set emergency-contacts {user: tx-sender, contact-id: contact-id} {
      contact-name: contact-name,
      contact-info: contact-info,
      relationship: relationship,
      priority-level: priority-level,
      notify-immediately: notify-immediately
    })
    (ok true)
  )
)

;; ================================
;; EMERGENCY BEACON OPERATIONS
;; ================================

;; Activate emergency beacon
(define-public (activate-emergency-beacon
  (emergency-type uint)
  (priority-level uint)
  (location-lat int)
  (location-lng int)
  (location-description (string-ascii 200))
  (message (string-ascii 500))
  (medical-info-needed bool)
  (responders-needed uint)
)
  (let (
    (emergency-id (var-get next-emergency-id))
    (user-profile (map-get? emergency-profiles tx-sender))
  )
    (asserts! (var-get emergency-system-active) err-unauthorized)
    (asserts! (is-valid-emergency-type emergency-type) err-invalid-input)
    (asserts! (is-valid-priority priority-level) err-invalid-input)
    (asserts! (> responders-needed u0) err-invalid-input)
    (asserts! (> (len message) u0) err-invalid-input)
    
    ;; Create emergency beacon record
    (map-set emergency-beacons emergency-id {
      sender: tx-sender,
      emergency-type: emergency-type,
      priority-level: priority-level,
      location-lat: location-lat,
      location-lng: location-lng,
      location-description: location-description,
      message: message,
      medical-info-needed: medical-info-needed,
      responders-needed: responders-needed,
      created-at: stacks-block-height,
      status: status-active,
      resolved-at: none,
      resolved-by: none
    })
    
    ;; Update statistics
    (update-area-stats location-lat location-lng true)
    (var-set next-emergency-id (+ emergency-id u1))
    (var-set total-active-emergencies (+ (var-get total-active-emergencies) u1))
    
    (ok emergency-id)
  )
)

;; Update emergency status
(define-public (update-emergency-status
  (emergency-id uint)
  (new-status uint)
  (update-message (string-ascii 300))
)
  (let (
    (emergency (unwrap! (map-get? emergency-beacons emergency-id) err-not-found))
    (update-id (var-get next-update-id))
  )
    (asserts! (var-get emergency-system-active) err-unauthorized)
    (asserts! (is-eq (get sender emergency) tx-sender) err-unauthorized)
    (asserts! (not (is-eq (get status emergency) status-resolved)) err-emergency-resolved)
    (asserts! (and (>= new-status status-active) (<= new-status status-cancelled)) err-invalid-input)
    
    ;; Update emergency record
    (map-set emergency-beacons emergency-id
      (merge emergency {
        status: new-status,
        resolved-at: (if (is-eq new-status status-resolved) (some stacks-block-height) none),
        resolved-by: (if (is-eq new-status status-resolved) (some tx-sender) none)
      })
    )
    
    ;; Create status update record
    (map-set emergency-updates {emergency-id: emergency-id, update-id: update-id} {
      updater: tx-sender,
      status-change: new-status,
      update-message: update-message,
      timestamp: stacks-block-height,
      location-update: false,
      new-lat: none,
      new-lng: none
    })
    
    ;; Update active emergency count if resolved
    (if (is-eq new-status status-resolved)
      (var-set total-active-emergencies (- (var-get total-active-emergencies) u1))
      true
    )
    
    (var-set next-update-id (+ update-id u1))
    (ok true)
  )
)

;; Update emergency location
(define-public (update-emergency-location
  (emergency-id uint)
  (new-lat int)
  (new-lng int)
  (update-message (string-ascii 300))
)
  (let (
    (emergency (unwrap! (map-get? emergency-beacons emergency-id) err-not-found))
    (update-id (var-get next-update-id))
  )
    (asserts! (var-get emergency-system-active) err-unauthorized)
    (asserts! (is-eq (get sender emergency) tx-sender) err-unauthorized)
    (asserts! (not (is-eq (get status emergency) status-resolved)) err-emergency-resolved)
    
    ;; Update emergency location
    (map-set emergency-beacons emergency-id
      (merge emergency {
        location-lat: new-lat,
        location-lng: new-lng
      })
    )
    
    ;; Create location update record
    (map-set emergency-updates {emergency-id: emergency-id, update-id: update-id} {
      updater: tx-sender,
      status-change: (get status emergency),
      update-message: update-message,
      timestamp: stacks-block-height,
      location-update: true,
      new-lat: (some new-lat),
      new-lng: (some new-lng)
    })
    
    (var-set next-update-id (+ update-id u1))
    (ok true)
  )
)

;; ================================
;; SYSTEM ADMINISTRATION
;; ================================

;; Emergency system toggle (owner only)
(define-public (toggle-emergency-system)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set emergency-system-active (not (var-get emergency-system-active)))
    (ok (var-get emergency-system-active))
  )
)

;; ================================
;; READ-ONLY FUNCTIONS
;; ================================

;; Get emergency profile
(define-read-only (get-emergency-profile (user principal))
  (map-get? emergency-profiles user)
)

;; Get emergency beacon details
(define-read-only (get-emergency-beacon (emergency-id uint))
  (map-get? emergency-beacons emergency-id)
)

;; Get emergency contact
(define-read-only (get-emergency-contact (user principal) (contact-id uint))
  (map-get? emergency-contacts {user: user, contact-id: contact-id})
)

;; Get area emergency statistics
(define-read-only (get-area-emergencies (lat int) (lng int))
  (let ((zone (get-location-zone lat lng)))
    (map-get? area-emergencies zone)
  )
)

;; Get emergency update
(define-read-only (get-emergency-update (emergency-id uint) (update-id uint))
  (map-get? emergency-updates {emergency-id: emergency-id, update-id: update-id})
)

;; Get system statistics
(define-read-only (get-system-stats)
  {
    total-profiles: (var-get total-profiles),
    total-active-emergencies: (var-get total-active-emergencies),
    next-emergency-id: (var-get next-emergency-id),
    system-active: (var-get emergency-system-active)
  }
)

