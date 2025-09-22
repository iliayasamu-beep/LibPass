;; LibPass Registry Contract - Library Pass Registry and Analytics
;; A comprehensive registry system for managing library networks and analytics

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-INVALID-INPUT (err u400))
(define-constant ERR-ALREADY-EXISTS (err u409))
(define-constant ERR-NETWORK-FULL (err u507))
(define-constant ERR-INVALID-PERMISSION (err u403))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-LIBRARIES u1000)
(define-constant MAX-NETWORKS u50)
(define-constant MAX-RESOURCE-TYPES u100)

;; Resource access levels
(define-constant RESOURCE-BOOKS u1)
(define-constant RESOURCE-COMPUTERS u2)
(define-constant RESOURCE-MEETING-ROOMS u3)
(define-constant RESOURCE-SPECIAL-COLLECTIONS u4)
(define-constant RESOURCE-STUDY-ROOMS u5)

;; Network types
(define-constant NETWORK-PUBLIC u1)
(define-constant NETWORK-ACADEMIC u2)
(define-constant NETWORK-PRIVATE u3)
(define-constant NETWORK-CONSORTIUM u4)

;; Data variables
(define-data-var total-libraries uint u0)
(define-data-var total-networks uint u0)
(define-data-var total-passes-issued uint u0)
(define-data-var registry-paused bool false)

;; Network registry - groups of libraries
(define-map library-networks uint {
    name: (string-utf8 64),
    description: (string-utf8 256),
    network-type: uint,
    admin: principal,
    active: bool,
    member-count: uint,
    created-at: uint
})

;; Network membership - which libraries belong to which networks
(define-map network-membership { network-id: uint, library-id: uint } {
    joined-at: uint,
    permissions: uint,
    active: bool
})

;; Resource types and their requirements
(define-map resource-types uint {
    name: (string-utf8 64),
    description: (string-utf8 128),
    min-access-level: uint,
    requires-reservation: bool,
    max-usage-hours: uint
})

;; Library resource inventory
(define-map library-resources { library-id: uint, resource-type: uint } {
    available-count: uint,
    total-count: uint,
    hourly-rate: uint,
    booking-required: bool
})

;; Usage statistics tracking
(define-map library-stats uint {
    total-passes-issued: uint,
    active-passes: uint,
    total-access-events: uint,
    last-activity: uint,
    monthly-revenue: uint
})

;; Pass usage tracking
(define-map pass-usage-history uint {
    total-uses: uint,
    last-used: uint,
    favorite-resource: uint,
    total-hours: uint
})

;; Administrator permissions for different operations
(define-map admin-roles principal {
    can-manage-networks: bool,
    can-manage-resources: bool,
    can-view-analytics: bool,
    can-emergency-override: bool
})

;; Revenue tracking for libraries
(define-map monthly-revenue { library-id: uint, month: uint, year: uint } uint)

;; System-wide configuration
(define-map system-config (string-ascii 32) uint)

;; Initialize default resource types
(map-set resource-types RESOURCE-BOOKS {
    name: u"Books & Literature",
    description: u"General book collection access",
    min-access-level: u10,
    requires-reservation: false,
    max-usage-hours: u24
})

(map-set resource-types RESOURCE-COMPUTERS {
    name: u"Computer Workstations",
    description: u"Desktop computer and internet access",
    min-access-level: u10,
    requires-reservation: true,
    max-usage-hours: u4
})

(map-set resource-types RESOURCE-MEETING-ROOMS {
    name: u"Meeting Rooms",
    description: u"Private meeting and conference rooms",
    min-access-level: u20,
    requires-reservation: true,
    max-usage-hours: u8
})

(map-set resource-types RESOURCE-SPECIAL-COLLECTIONS {
    name: u"Special Collections",
    description: u"Rare books and special archive access",
    min-access-level: u30,
    requires-reservation: true,
    max-usage-hours: u6
})

(map-set resource-types RESOURCE-STUDY-ROOMS {
    name: u"Private Study Rooms",
    description: u"Individual study spaces",
    min-access-level: u20,
    requires-reservation: true,
    max-usage-hours: u12
})

;; Initialize system configuration
(map-set system-config "max-passes-per-user" u5)
(map-set system-config "pass-transfer-fee" u100000) ;; 0.1 STX in microSTX
(map-set system-config "network-join-fee" u500000) ;; 0.5 STX

;; Set contract owner as super admin
(map-set admin-roles CONTRACT-OWNER {
    can-manage-networks: true,
    can-manage-resources: true,
    can-view-analytics: true,
    can-emergency-override: true
})

;; Create a new library network
(define-public (create-network (name (string-utf8 64)) (description (string-utf8 256)) 
                               (network-type uint))
    (let (
        (new-network-id (+ (var-get total-networks) u1))
        (admin-perms (default-to 
            { can-manage-networks: false, can-manage-resources: false, 
              can-view-analytics: false, can-emergency-override: false }
            (map-get? admin-roles tx-sender)))
    )
        (asserts! (not (var-get registry-paused)) ERR-INVALID-PERMISSION)
        (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                     (get can-manage-networks admin-perms)) ERR-UNAUTHORIZED)
        (asserts! (<= new-network-id MAX-NETWORKS) ERR-NETWORK-FULL)
        (asserts! (<= network-type u4) ERR-INVALID-INPUT)
        
        (map-set library-networks new-network-id {
            name: name,
            description: description,
            network-type: network-type,
            admin: tx-sender,
            active: true,
            member-count: u0,
            created-at: stacks-block-height
        })
        
        (var-set total-networks new-network-id)
        (ok new-network-id)
    )
)

;; Add library to a network
(define-public (join-network (network-id uint) (library-id uint))
    (let (
        (network-info (unwrap! (map-get? library-networks network-id) ERR-NOT-FOUND))
        (membership-key { network-id: network-id, library-id: library-id })
    )
        (asserts! (not (var-get registry-paused)) ERR-INVALID-PERMISSION)
        (asserts! (get active network-info) ERR-INVALID-INPUT)
        (asserts! (or (is-eq tx-sender (get admin network-info))
                     (is-eq tx-sender CONTRACT-OWNER)) ERR-UNAUTHORIZED)
        (asserts! (is-none (map-get? network-membership membership-key)) ERR-ALREADY-EXISTS)
        
        ;; Add membership
        (map-set network-membership membership-key {
            joined-at: stacks-block-height,
            permissions: u1, ;; Basic permissions
            active: true
        })
        
        ;; Update member count
        (map-set library-networks network-id 
            (merge network-info { member-count: (+ (get member-count network-info) u1) }))
        
        (ok true)
    )
)

;; Record pass usage event
(define-public (record-usage (pass-id uint) (library-id uint) (resource-type uint) 
                            (duration-hours uint))
    (let (
        (current-usage (default-to 
            { total-uses: u0, last-used: u0, favorite-resource: u0, total-hours: u0 }
            (map-get? pass-usage-history pass-id)))
        (current-stats (default-to
            { total-passes-issued: u0, active-passes: u0, total-access-events: u0, 
              last-activity: u0, monthly-revenue: u0 }
            (map-get? library-stats library-id)))
    )
        (asserts! (not (var-get registry-paused)) ERR-INVALID-PERMISSION)
        
        ;; Update pass usage history
        (map-set pass-usage-history pass-id {
            total-uses: (+ (get total-uses current-usage) u1),
            last-used: stacks-block-height,
            favorite-resource: (if (> (get total-uses current-usage) u0) 
                                 (get favorite-resource current-usage) resource-type),
            total-hours: (+ (get total-hours current-usage) duration-hours)
        })
        
        ;; Update library statistics
        (map-set library-stats library-id (merge current-stats {
            total-access-events: (+ (get total-access-events current-stats) u1),
            last-activity: stacks-block-height
        }))
        
        (ok true)
    )
)

;; Set up library resources
(define-public (setup-library-resource (library-id uint) (resource-type uint) 
                                       (total-count uint) (hourly-rate uint))
    (let (
        (resource-info (unwrap! (map-get? resource-types resource-type) ERR-NOT-FOUND))
        (resource-key { library-id: library-id, resource-type: resource-type })
    )
        (asserts! (not (var-get registry-paused)) ERR-INVALID-PERMISSION)
        (asserts! (> total-count u0) ERR-INVALID-INPUT)
        
        (map-set library-resources resource-key {
            available-count: total-count,
            total-count: total-count,
            hourly-rate: hourly-rate,
            booking-required: (get requires-reservation resource-info)
        })
        
        (ok true)
    )
)

;; Update pass statistics when new pass is issued
(define-public (increment-pass-stats (library-id uint))
    (let (
        (current-stats (default-to
            { total-passes-issued: u0, active-passes: u0, total-access-events: u0, 
              last-activity: u0, monthly-revenue: u0 }
            (map-get? library-stats library-id)))
    )
        (asserts! (not (var-get registry-paused)) ERR-INVALID-PERMISSION)
        
        (map-set library-stats library-id (merge current-stats {
            total-passes-issued: (+ (get total-passes-issued current-stats) u1),
            active-passes: (+ (get active-passes current-stats) u1)
        }))
        
        (var-set total-passes-issued (+ (var-get total-passes-issued) u1))
        (ok true)
    )
)

;; Get network information
(define-read-only (get-network-info (network-id uint))
    (map-get? library-networks network-id)
)

;; Get network membership status
(define-read-only (get-membership-status (network-id uint) (library-id uint))
    (map-get? network-membership { network-id: network-id, library-id: library-id })
)

;; Get resource type information
(define-read-only (get-resource-type (resource-type uint))
    (map-get? resource-types resource-type)
)

;; Get library resource availability
(define-read-only (get-library-resource (library-id uint) (resource-type uint))
    (map-get? library-resources { library-id: library-id, resource-type: resource-type })
)

;; Get library statistics
(define-read-only (get-library-stats (library-id uint))
    (map-get? library-stats library-id)
)

;; Get pass usage history
(define-read-only (get-pass-usage (pass-id uint))
    (map-get? pass-usage-history pass-id)
)

;; Get system-wide statistics
(define-read-only (get-system-stats)
    {
        total-libraries: (var-get total-libraries),
        total-networks: (var-get total-networks),
        total-passes-issued: (var-get total-passes-issued),
        registry-paused: (var-get registry-paused)
    }
)

;; Get system configuration value
(define-read-only (get-system-config (key (string-ascii 32)))
    (map-get? system-config key)
)

;; Admin function to grant roles
(define-public (grant-admin-role (user principal) (can-networks bool) (can-resources bool) 
                                 (can-analytics bool) (can-emergency bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        
        (map-set admin-roles user {
            can-manage-networks: can-networks,
            can-manage-resources: can-resources,
            can-view-analytics: can-analytics,
            can-emergency-override: can-emergency
        })
        
        (ok true)
    )
)

;; Emergency function to pause registry
(define-public (toggle-registry-pause)
    (let (
        (admin-perms (default-to 
            { can-manage-networks: false, can-manage-resources: false, 
              can-view-analytics: false, can-emergency-override: false }
            (map-get? admin-roles tx-sender)))
    )
        (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                     (get can-emergency-override admin-perms)) ERR-UNAUTHORIZED)
        
        (var-set registry-paused (not (var-get registry-paused)))
        (ok (var-get registry-paused))
    )
)

;; Update system configuration
(define-public (update-system-config (key (string-ascii 32)) (value uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (map-set system-config key value)
        (ok true)
    )
)
