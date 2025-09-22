;; LibPass Core Contract - Library Pass NFTs
;; A comprehensive NFT system for library membership passes

;; NFT implementation (SIP009 compatible functions included)

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-INVALID-INPUT (err u400))
(define-constant ERR-EXPIRED-PASS (err u410))
(define-constant ERR-INSUFFICIENT-ACCESS (err u403))
(define-constant ERR-TRANSFER-NOT-ALLOWED (err u405))
(define-constant ERR-ALREADY-EXISTS (err u409))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-PASS-ID u999999)
(define-constant SECONDS-IN-YEAR u31536000) ;; 365 * 24 * 60 * 60

;; Pass types with access levels
(define-constant PASS-TYPE-BASIC u1)
(define-constant PASS-TYPE-PREMIUM u2)
(define-constant PASS-TYPE-VIP u3)

;; Access levels for different resources
(define-constant ACCESS-BASIC u10)
(define-constant ACCESS-PREMIUM u20)
(define-constant ACCESS-VIP u30)

;; Data variables
(define-data-var last-token-id uint u0)
(define-data-var contract-uri (optional (string-utf8 256)) none)

;; NFT definition
(define-non-fungible-token LibPass uint)

;; Pass metadata structure
(define-map pass-metadata uint {
    library-id: uint,
    pass-type: uint,
    issue-date: uint,
    expiration-date: uint,
    access-level: uint,
    transferable: bool
})

;; Library information
(define-map library-registry uint {
    name: (string-utf8 64),
    location: (string-utf8 128),
    active: bool,
    admin: principal
})

;; User pass counts
(define-map user-pass-count principal uint)

;; Pass type configurations
(define-map pass-type-config uint {
    name: (string-utf8 32),
    access-level: uint,
    duration-months: uint,
    transferable: bool
})

;; Admin permissions
(define-map admin-permissions principal bool)

;; Initialize pass type configurations
(map-set pass-type-config PASS-TYPE-BASIC {
    name: u"Basic Pass",
    access-level: ACCESS-BASIC,
    duration-months: u12,
    transferable: true
})

(map-set pass-type-config PASS-TYPE-PREMIUM {
    name: u"Premium Pass",
    access-level: ACCESS-PREMIUM,
    duration-months: u12,
    transferable: true
})

(map-set pass-type-config PASS-TYPE-VIP {
    name: u"VIP Pass",
    access-level: ACCESS-VIP,
    duration-months: u24,
    transferable: false
})

;; Set initial admin
(map-set admin-permissions CONTRACT-OWNER true)

;; SIP009 required functions
(define-read-only (get-last-token-id)
    (ok (var-get last-token-id))
)

(define-read-only (get-token-uri (token-id uint))
    (ok (var-get contract-uri))
)

(define-read-only (get-owner (token-id uint))
    (ok (nft-get-owner? LibPass token-id))
)

;; Transfer function
(define-public (transfer (token-id uint) (sender principal) (recipient principal))
    (let (
        (pass-info (unwrap! (map-get? pass-metadata token-id) ERR-NOT-FOUND))
    )
        (asserts! (is-eq tx-sender sender) ERR-UNAUTHORIZED)
        (asserts! (get transferable pass-info) ERR-TRANSFER-NOT-ALLOWED)
        (asserts! (> (get expiration-date pass-info) stacks-block-height) ERR-EXPIRED-PASS)
        
        ;; Update user pass counts
        (map-set user-pass-count sender 
            (- (default-to u0 (map-get? user-pass-count sender)) u1))
        (map-set user-pass-count recipient 
            (+ (default-to u0 (map-get? user-pass-count recipient)) u1))
        
        (nft-transfer? LibPass token-id sender recipient)
    )
)

;; Mint new library pass
(define-public (mint-pass (library-id uint) (pass-type uint) (recipient principal))
    (let (
        (new-token-id (+ (var-get last-token-id) u1))
        (pass-config (unwrap! (map-get? pass-type-config pass-type) ERR-INVALID-INPUT))
        (library-info (unwrap! (map-get? library-registry library-id) ERR-NOT-FOUND))
        (duration-seconds (* (get duration-months pass-config) u30 u24 u3600)) ;; approximate
        (expiration-date (+ stacks-block-height duration-seconds))
    )
        (asserts! (get active library-info) ERR-INVALID-INPUT)
        (asserts! (or (is-eq tx-sender CONTRACT-OWNER) 
                     (is-eq tx-sender (get admin library-info))
                     (default-to false (map-get? admin-permissions tx-sender))) ERR-UNAUTHORIZED)
        (asserts! (<= new-token-id MAX-PASS-ID) ERR-INVALID-INPUT)
        
        ;; Mint the NFT
        (try! (nft-mint? LibPass new-token-id recipient))
        
        ;; Set pass metadata
        (map-set pass-metadata new-token-id {
            library-id: library-id,
            pass-type: pass-type,
            issue-date: stacks-block-height,
            expiration-date: expiration-date,
            access-level: (get access-level pass-config),
            transferable: (get transferable pass-config)
        })
        
        ;; Update user pass count
        (map-set user-pass-count recipient 
            (+ (default-to u0 (map-get? user-pass-count recipient)) u1))
        
        ;; Update last token ID
        (var-set last-token-id new-token-id)
        
        (ok new-token-id)
    )
)

;; Register a new library
(define-public (register-library (library-id uint) (name (string-utf8 64)) 
                                (location (string-utf8 128)) (admin principal))
    (begin
        (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                     (default-to false (map-get? admin-permissions tx-sender))) ERR-UNAUTHORIZED)
        (asserts! (is-none (map-get? library-registry library-id)) ERR-ALREADY-EXISTS)
        
        (map-set library-registry library-id {
            name: name,
            location: location,
            active: true,
            admin: admin
        })
        
        (ok true)
    )
)

;; Verify pass access for a resource
(define-read-only (verify-access (token-id uint) (required-access-level uint))
    (let (
        (pass-info (unwrap! (map-get? pass-metadata token-id) ERR-NOT-FOUND))
    )
        (if (and (> (get expiration-date pass-info) stacks-block-height)
                 (>= (get access-level pass-info) required-access-level))
            (ok true)
            ERR-INSUFFICIENT-ACCESS
        )
    )
)

;; Get pass information
(define-read-only (get-pass-info (token-id uint))
    (map-get? pass-metadata token-id)
)

;; Get library information
(define-read-only (get-library-info (library-id uint))
    (map-get? library-registry library-id)
)

;; Get user's pass count
(define-read-only (get-user-pass-count (user principal))
    (default-to u0 (map-get? user-pass-count user))
)

;; Check if pass is expired
(define-read-only (is-pass-expired (token-id uint))
    (match (map-get? pass-metadata token-id)
        pass-info (ok (<= (get expiration-date pass-info) stacks-block-height))
        ERR-NOT-FOUND
    )
)

;; Get pass type configuration
(define-read-only (get-pass-type-config (pass-type uint))
    (map-get? pass-type-config pass-type)
)

;; Admin function to set contract URI
(define-public (set-contract-uri (uri (optional (string-utf8 256))))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (var-set contract-uri uri)
        (ok true)
    )
)

;; Admin function to grant permissions
(define-public (grant-admin-permission (user principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (map-set admin-permissions user true)
        (ok true)
    )
)

;; Admin function to revoke permissions
(define-public (revoke-admin-permission (user principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (map-delete admin-permissions user)
        (ok true)
    )
)

;; Emergency function to deactivate library
(define-public (deactivate-library (library-id uint))
    (let (
        (library-info (unwrap! (map-get? library-registry library-id) ERR-NOT-FOUND))
    )
        (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                     (default-to false (map-get? admin-permissions tx-sender))) ERR-UNAUTHORIZED)
        
        (map-set library-registry library-id (merge library-info { active: false }))
        (ok true)
    )
)

