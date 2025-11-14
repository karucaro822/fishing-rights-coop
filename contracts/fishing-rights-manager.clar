;; Fishing Rights Cooperative Management System
;; Manages tokenized fishing rights, zone access, and catch quotas for fisherfolk cooperatives

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-member-not-found (err u102))
(define-constant err-zone-not-found (err u103))
(define-constant err-right-not-found (err u104))
(define-constant err-zone-inactive (err u105))
(define-constant err-quota-exceeded (err u106))
(define-constant err-invalid-amount (err u107))
(define-constant err-right-expired (err u108))
(define-constant err-zone-at-capacity (err u109))
(define-constant err-already-exists (err u110))
(define-constant err-invalid-transfer (err u111))
(define-constant err-insufficient-quota (err u112))
(define-constant err-member-not-active (err u113))
(define-constant err-invalid-zone (err u114))
(define-constant err-cooperative-not-initialized (err u115))

;; Data Variables
(define-data-var cooperative-name (string-ascii 100) "")
(define-data-var cooperative-admin principal contract-owner)
(define-data-var cooperative-initialized bool false)
(define-data-var total-zones uint u0)
(define-data-var total-members uint u0)
(define-data-var total-rights-issued uint u0)
(define-data-var fishing-season-active bool true)

;; Data Maps

;; Fishing Zone Registry
(define-map fishing-zones
    { zone-id: uint }
    {
        zone-name: (string-ascii 50),
        location-lat: int,
        location-long: int,
        max-capacity: uint,
        current-occupancy: uint,
        zone-active: bool,
        seasonal-start: uint,
        seasonal-end: uint,
        quota-limit-per-season: uint,
        created-at: uint
    }
)

;; Member Registry
(define-map cooperative-members
    { member: principal }
    {
        member-id: uint,
        registration-date: uint,
        member-active: bool,
        total-quota-allocated: uint,
        total-quota-used: uint,
        violations-count: uint,
        member-type: (string-ascii 20)
    }
)

;; Fishing Rights Tokens
(define-map fishing-rights
    { right-id: uint }
    {
        owner: principal,
        zone-id: uint,
        issue-date: uint,
        expiry-date: uint,
        right-active: bool,
        quota-allocation: uint,
        quota-remaining: uint,
        transferable: bool
    }
)

;; Member Rights Lookup
(define-map member-rights-list
    { member: principal, zone-id: uint }
    { right-ids: (list 50 uint) }
)

;; Catch Records
(define-map catch-records
    { record-id: uint }
    {
        member: principal,
        zone-id: uint,
        right-id: uint,
        catch-amount: uint,
        catch-date: uint,
        species-type: (string-ascii 30),
        verified: bool
    }
)

;; Activity Logs
(define-map activity-logs
    { log-id: uint }
    {
        action-type: (string-ascii 50),
        actor: principal,
        timestamp: uint,
        zone-id: uint,
        details: (string-ascii 100)
    }
)

;; Quota Allocations per Season
(define-map seasonal-quotas
    { member: principal, season: uint }
    {
        allocated: uint,
        used: uint,
        remaining: uint
    }
)

;; Zone Access Permissions
(define-map zone-access
    { member: principal, zone-id: uint }
    { has-access: bool, granted-at: uint }
)

;; Counters
(define-data-var next-record-id uint u1)
(define-data-var next-right-id uint u1)
(define-data-var next-log-id uint u1)
(define-data-var current-season uint u1)

;; Private Functions

(define-private (is-cooperative-admin (caller principal))
    (is-eq caller (var-get cooperative-admin))
)

(define-private (is-member-active (member principal))
    (match (map-get? cooperative-members { member: member })
        member-data (get member-active member-data)
        false
    )
)

(define-private (get-current-block-height)
    stacks-block-height
)

(define-private (log-activity (action (string-ascii 50)) (actor principal) (zone uint) (detail (string-ascii 100)))
    (let
        (
            (log-id (var-get next-log-id))
        )
        (begin
            (map-set activity-logs
                { log-id: log-id }
                {
                    action-type: action,
                    actor: actor,
                    timestamp: (get-current-block-height),
                    zone-id: zone,
                    details: detail
                }
            )
            (var-set next-log-id (+ log-id u1))
            true
        )
    )
)

;; Public Functions - Administrative

(define-public (initialize-cooperative (name (string-ascii 100)) (admin principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (not (var-get cooperative-initialized)) err-already-exists)
        (var-set cooperative-name name)
        (var-set cooperative-admin admin)
        (var-set cooperative-initialized true)
        (log-activity "COOP_INITIALIZED" tx-sender u0 "Cooperative system activated")
        (ok true)
    )
)

(define-public (add-fishing-zone 
    (zone-name (string-ascii 50))
    (lat int)
    (long int)
    (capacity uint)
    (seasonal-start uint)
    (seasonal-end uint)
    (quota-limit uint))
    (let
        (
            (zone-id (+ (var-get total-zones) u1))
        )
        (asserts! (var-get cooperative-initialized) err-cooperative-not-initialized)
        (asserts! (is-cooperative-admin tx-sender) err-not-authorized)
        (asserts! (> capacity u0) err-invalid-amount)
        (map-set fishing-zones
            { zone-id: zone-id }
            {
                zone-name: zone-name,
                location-lat: lat,
                location-long: long,
                max-capacity: capacity,
                current-occupancy: u0,
                zone-active: true,
                seasonal-start: seasonal-start,
                seasonal-end: seasonal-end,
                quota-limit-per-season: quota-limit,
                created-at: (get-current-block-height)
            }
        )
        (var-set total-zones zone-id)
        (log-activity "ZONE_ADDED" tx-sender zone-id zone-name)
        (ok zone-id)
    )
)

(define-public (update-zone-status (zone-id uint) (active bool))
    (let
        (
            (zone (unwrap! (map-get? fishing-zones { zone-id: zone-id }) err-zone-not-found))
        )
        (asserts! (is-cooperative-admin tx-sender) err-not-authorized)
        (map-set fishing-zones
            { zone-id: zone-id }
            (merge zone { zone-active: active })
        )
        (log-activity "ZONE_STATUS_UPDATED" tx-sender zone-id "Status modified")
        (ok true)
    )
)

(define-public (register-member (member principal) (member-type (string-ascii 20)))
    (let
        (
            (member-id (+ (var-get total-members) u1))
        )
        (asserts! (var-get cooperative-initialized) err-cooperative-not-initialized)
        (asserts! (is-cooperative-admin tx-sender) err-not-authorized)
        (asserts! (is-none (map-get? cooperative-members { member: member })) err-already-exists)
        (map-set cooperative-members
            { member: member }
            {
                member-id: member-id,
                registration-date: (get-current-block-height),
                member-active: true,
                total-quota-allocated: u0,
                total-quota-used: u0,
                violations-count: u0,
                member-type: member-type
            }
        )
        (var-set total-members member-id)
        (log-activity "MEMBER_REGISTERED" member u0 member-type)
        (ok member-id)
    )
)

(define-public (deactivate-member (member principal))
    (let
        (
            (member-data (unwrap! (map-get? cooperative-members { member: member }) err-member-not-found))
        )
        (asserts! (is-cooperative-admin tx-sender) err-not-authorized)
        (map-set cooperative-members
            { member: member }
            (merge member-data { member-active: false })
        )
        (log-activity "MEMBER_DEACTIVATED" member u0 "Membership suspended")
        (ok true)
    )
)

;; Public Functions - Member Operations

(define-public (acquire-fishing-right 
    (zone-id uint)
    (quota-amount uint)
    (duration-blocks uint)
    (transferable bool))
    (let
        (
            (zone (unwrap! (map-get? fishing-zones { zone-id: zone-id }) err-zone-not-found))
            (member-data (unwrap! (map-get? cooperative-members { member: tx-sender }) err-member-not-found))
            (right-id (var-get next-right-id))
            (expiry (+ (get-current-block-height) duration-blocks))
        )
        (asserts! (get member-active member-data) err-member-not-active)
        (asserts! (get zone-active zone) err-zone-inactive)
        (asserts! (> quota-amount u0) err-invalid-amount)
        (asserts! (< (get current-occupancy zone) (get max-capacity zone)) err-zone-at-capacity)
        
        (map-set fishing-rights
            { right-id: right-id }
            {
                owner: tx-sender,
                zone-id: zone-id,
                issue-date: (get-current-block-height),
                expiry-date: expiry,
                right-active: true,
                quota-allocation: quota-amount,
                quota-remaining: quota-amount,
                transferable: transferable
            }
        )
        
        (map-set fishing-zones
            { zone-id: zone-id }
            (merge zone { current-occupancy: (+ (get current-occupancy zone) u1) })
        )
        
        (map-set cooperative-members
            { member: tx-sender }
            (merge member-data { total-quota-allocated: (+ (get total-quota-allocated member-data) quota-amount) })
        )
        
        (var-set next-right-id (+ right-id u1))
        (var-set total-rights-issued (+ (var-get total-rights-issued) u1))
        (log-activity "RIGHT_ACQUIRED" tx-sender zone-id "Fishing right issued")
        (ok right-id)
    )
)

(define-public (transfer-fishing-right (right-id uint) (new-owner principal))
    (let
        (
            (right (unwrap! (map-get? fishing-rights { right-id: right-id }) err-right-not-found))
            (recipient-data (unwrap! (map-get? cooperative-members { member: new-owner }) err-member-not-found))
        )
        (asserts! (is-eq (get owner right) tx-sender) err-not-authorized)
        (asserts! (get transferable right) err-invalid-transfer)
        (asserts! (get right-active right) err-right-expired)
        (asserts! (get member-active recipient-data) err-member-not-active)
        
        (map-set fishing-rights
            { right-id: right-id }
            (merge right { owner: new-owner })
        )
        
        (log-activity "RIGHT_TRANSFERRED" tx-sender (get zone-id right) "Ownership changed")
        (ok true)
    )
)

(define-public (record-catch 
    (right-id uint)
    (catch-amount uint)
    (species (string-ascii 30)))
    (let
        (
            (right (unwrap! (map-get? fishing-rights { right-id: right-id }) err-right-not-found))
            (member-data (unwrap! (map-get? cooperative-members { member: tx-sender }) err-member-not-found))
            (record-id (var-get next-record-id))
        )
        (asserts! (is-eq (get owner right) tx-sender) err-not-authorized)
        (asserts! (get right-active right) err-right-expired)
        (asserts! (> catch-amount u0) err-invalid-amount)
        (asserts! (<= catch-amount (get quota-remaining right)) err-quota-exceeded)
        
        (map-set catch-records
            { record-id: record-id }
            {
                member: tx-sender,
                zone-id: (get zone-id right),
                right-id: right-id,
                catch-amount: catch-amount,
                catch-date: (get-current-block-height),
                species-type: species,
                verified: false
            }
        )
        
        (map-set fishing-rights
            { right-id: right-id }
            (merge right { quota-remaining: (- (get quota-remaining right) catch-amount) })
        )
        
        (map-set cooperative-members
            { member: tx-sender }
            (merge member-data { total-quota-used: (+ (get total-quota-used member-data) catch-amount) })
        )
        
        (var-set next-record-id (+ record-id u1))
        (log-activity "CATCH_RECORDED" tx-sender (get zone-id right) species)
        (ok record-id)
    )
)

(define-public (renew-fishing-right (right-id uint) (additional-blocks uint))
    (let
        (
            (right (unwrap! (map-get? fishing-rights { right-id: right-id }) err-right-not-found))
        )
        (asserts! (is-eq (get owner right) tx-sender) err-not-authorized)
        (asserts! (get right-active right) err-right-expired)
        
        (map-set fishing-rights
            { right-id: right-id }
            (merge right { expiry-date: (+ (get expiry-date right) additional-blocks) })
        )
        
        (log-activity "RIGHT_RENEWED" tx-sender (get zone-id right) "Validity extended")
        (ok true)
    )
)

(define-public (verify-catch-record (record-id uint))
    (let
        (
            (record (unwrap! (map-get? catch-records { record-id: record-id }) err-right-not-found))
        )
        (asserts! (is-cooperative-admin tx-sender) err-not-authorized)
        
        (map-set catch-records
            { record-id: record-id }
            (merge record { verified: true })
        )
        
        (log-activity "CATCH_VERIFIED" tx-sender (get zone-id record) "Record confirmed")
        (ok true)
    )
)

(define-public (allocate-seasonal-quota (member principal) (season uint) (amount uint))
    (let
        (
            (member-data (unwrap! (map-get? cooperative-members { member: member }) err-member-not-found))
        )
        (asserts! (is-cooperative-admin tx-sender) err-not-authorized)
        (asserts! (get member-active member-data) err-member-not-active)
        (asserts! (> amount u0) err-invalid-amount)
        
        (map-set seasonal-quotas
            { member: member, season: season }
            {
                allocated: amount,
                used: u0,
                remaining: amount
            }
        )
        
        (log-activity "QUOTA_ALLOCATED" member u0 "Seasonal quota assigned")
        (ok true)
    )
)

(define-public (grant-zone-access (member principal) (zone-id uint))
    (let
        (
            (zone (unwrap! (map-get? fishing-zones { zone-id: zone-id }) err-zone-not-found))
            (member-data (unwrap! (map-get? cooperative-members { member: member }) err-member-not-found))
        )
        (asserts! (is-cooperative-admin tx-sender) err-not-authorized)
        (asserts! (get member-active member-data) err-member-not-active)
        
        (map-set zone-access
            { member: member, zone-id: zone-id }
            { has-access: true, granted-at: (get-current-block-height) }
        )
        
        (log-activity "ACCESS_GRANTED" member zone-id "Zone access authorized")
        (ok true)
    )
)

(define-public (revoke-zone-access (member principal) (zone-id uint))
    (begin
        (asserts! (is-cooperative-admin tx-sender) err-not-authorized)
        
        (map-set zone-access
            { member: member, zone-id: zone-id }
            { has-access: false, granted-at: (get-current-block-height) }
        )
        
        (log-activity "ACCESS_REVOKED" member zone-id "Zone access removed")
        (ok true)
    )
)

(define-public (toggle-fishing-season (active bool))
    (begin
        (asserts! (is-cooperative-admin tx-sender) err-not-authorized)
        (var-set fishing-season-active active)
        (log-activity "SEASON_TOGGLED" tx-sender u0 "Season status changed")
        (ok true)
    )
)

;; Read-Only Functions

(define-read-only (get-zone-details (zone-id uint))
    (ok (map-get? fishing-zones { zone-id: zone-id }))
)

(define-read-only (get-member-info (member principal))
    (ok (map-get? cooperative-members { member: member }))
)

(define-read-only (get-fishing-right (right-id uint))
    (ok (map-get? fishing-rights { right-id: right-id }))
)

(define-read-only (get-catch-record (record-id uint))
    (ok (map-get? catch-records { record-id: record-id }))
)

(define-read-only (get-seasonal-quota (member principal) (season uint))
    (ok (map-get? seasonal-quotas { member: member, season: season }))
)

(define-read-only (check-zone-access (member principal) (zone-id uint))
    (ok (map-get? zone-access { member: member, zone-id: zone-id }))
)

(define-read-only (get-activity-log (log-id uint))
    (ok (map-get? activity-logs { log-id: log-id }))
)

(define-read-only (get-cooperative-stats)
    (ok {
        name: (var-get cooperative-name),
        admin: (var-get cooperative-admin),
        initialized: (var-get cooperative-initialized),
        total-zones: (var-get total-zones),
        total-members: (var-get total-members),
        total-rights-issued: (var-get total-rights-issued),
        season-active: (var-get fishing-season-active),
        current-season: (var-get current-season)
    })
)

(define-read-only (verify-access-permission (member principal) (zone-id uint) (right-id uint))
    (let
        (
            (right (map-get? fishing-rights { right-id: right-id }))
            (access (map-get? zone-access { member: member, zone-id: zone-id }))
            (member-data (map-get? cooperative-members { member: member }))
        )
        (ok {
            has-valid-right: (and 
                (is-some right)
                (is-eq (get owner (unwrap-panic right)) member)
                (get right-active (unwrap-panic right))
                (> (get expiry-date (unwrap-panic right)) (get-current-block-height))
            ),
            has-zone-access: (match access
                access-data (get has-access access-data)
                false
            ),
            is-active-member: (match member-data
                data (get member-active data)
                false
            )
        })
    )
)

(define-read-only (check-quota-balance (member principal))
    (match (map-get? cooperative-members { member: member })
        member-data (ok {
            allocated: (get total-quota-allocated member-data),
            used: (get total-quota-used member-data),
            remaining: (- (get total-quota-allocated member-data) (get total-quota-used member-data))
        })
        err-member-not-found
    )
)

(define-read-only (get-zone-occupancy (zone-id uint))
    (match (map-get? fishing-zones { zone-id: zone-id })
        zone-data (ok {
            current: (get current-occupancy zone-data),
            maximum: (get max-capacity zone-data),
            available: (- (get max-capacity zone-data) (get current-occupancy zone-data)),
            at-capacity: (>= (get current-occupancy zone-data) (get max-capacity zone-data))
        })
        err-zone-not-found
    )
)

(define-read-only (is-right-valid (right-id uint))
    (match (map-get? fishing-rights { right-id: right-id })
        right-data (ok (and
            (get right-active right-data)
            (> (get expiry-date right-data) (get-current-block-height))
            (> (get quota-remaining right-data) u0)
        ))
        err-right-not-found
    )
)

(define-read-only (get-cooperative-name)
    (ok (var-get cooperative-name))
)

(define-read-only (get-cooperative-admin)
    (ok (var-get cooperative-admin))
)

(define-read-only (is-fishing-season-active)
    (ok (var-get fishing-season-active))
)

;; title: fishing-rights-manager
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

