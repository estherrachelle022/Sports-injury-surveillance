;; Injury Tracker
;; Athletic safety platform for tracking sports injuries, concussion protocols, and return-to-play clearances

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-severity (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-not-cleared (err u105))
(define-constant err-protocol-incomplete (err u106))

;; Data Variables
(define-data-var injury-id-nonce uint u0)
(define-data-var athlete-id-nonce uint u0)
(define-data-var clearance-id-nonce uint u0)
(define-data-var protocol-id-nonce uint u0)

;; Severity: 1=minor, 2=moderate, 3=severe, 4=career-threatening
;; Status: 1=active, 2=recovering, 3=cleared, 4=retired
;; Protocol Stage: 1=baseline, 2=rest, 3=light-activity, 4=practice, 5=full-clearance
;; Clearance Status: 1=pending, 2=approved, 3=denied

;; Data Maps

;; Athletes registry
(define-map athletes
    { athlete-id: uint }
    {
        name: (string-ascii 100),
        sport: (string-ascii 50),
        position: (string-ascii 50),
        team: (string-ascii 100),
        age: uint,
        registered-at: uint,
        status: uint
    }
)

;; Injury records
(define-map injuries
    { injury-id: uint }
    {
        athlete-id: uint,
        injury-type: (string-ascii 100),
        body-part: (string-ascii 50),
        severity: uint,
        occurred-at: uint,
        description: (string-utf8 500),
        status: uint,
        reported-by: principal,
        is-concussion: bool
    }
)

;; Concussion protocols
(define-map concussion-protocols
    { protocol-id: uint }
    {
        injury-id: uint,
        athlete-id: uint,
        current-stage: uint,
        baseline-score: uint,
        started-at: uint,
        last-updated: uint,
        symptoms: (string-utf8 300),
        cleared: bool
    }
)

;; Recovery progress tracking
(define-map recovery-logs
    { injury-id: uint, log-index: uint }
    {
        log-date: uint,
        symptoms: (string-utf8 300),
        pain-level: uint,
        mobility-score: uint,
        notes: (string-utf8 400),
        logged-by: principal
    }
)

(define-map recovery-log-count
    { injury-id: uint }
    { count: uint }
)

;; Return-to-play clearances
(define-map clearances
    { clearance-id: uint }
    {
        injury-id: uint,
        athlete-id: uint,
        requested-by: principal,
        requested-at: uint,
        physician-approved: bool,
        trainer-approved: bool,
        coach-approved: bool,
        final-status: uint,
        restrictions: (string-utf8 300),
        cleared-at: (optional uint)
    }
)

;; Medical staff authorization
(define-map authorized-staff
    { staff-member: principal }
    {
        role: (string-ascii 50),
        authorized: bool,
        organization: (string-ascii 100)
    }
)

;; Injury statistics by athlete
(define-map athlete-injury-stats
    { athlete-id: uint }
    {
        total-injuries: uint,
        concussions: uint,
        severe-injuries: uint,
        days-missed: uint,
        last-injury: uint
    }
)

;; Team/sport statistics
(define-map sport-statistics
    { sport: (string-ascii 50) }
    {
        total-injuries: uint,
        concussions: uint,
        average-severity: uint,
        most-common-injury: (string-ascii 100)
    }
)

;; Read-only functions

(define-read-only (get-athlete (athlete-id uint))
    (map-get? athletes { athlete-id: athlete-id })
)

(define-read-only (get-injury (injury-id uint))
    (map-get? injuries { injury-id: injury-id })
)

(define-read-only (get-concussion-protocol (protocol-id uint))
    (map-get? concussion-protocols { protocol-id: protocol-id })
)

(define-read-only (get-recovery-log (injury-id uint) (log-index uint))
    (map-get? recovery-logs { injury-id: injury-id, log-index: log-index })
)

(define-read-only (get-clearance (clearance-id uint))
    (map-get? clearances { clearance-id: clearance-id })
)

(define-read-only (get-athlete-stats (athlete-id uint))
    (map-get? athlete-injury-stats { athlete-id: athlete-id })
)

(define-read-only (get-sport-statistics (sport (string-ascii 50)))
    (map-get? sport-statistics { sport: sport })
)

(define-read-only (is-staff-authorized (staff-member principal))
    (default-to false (get authorized (map-get? authorized-staff { staff-member: staff-member })))
)

(define-read-only (get-staff-role (staff-member principal))
    (get role (map-get? authorized-staff { staff-member: staff-member }))
)

;; Authorization functions

(define-public (authorize-staff (staff-member principal) (role (string-ascii 50)) (organization (string-ascii 100)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-staff
            { staff-member: staff-member }
            {
                role: role,
                authorized: true,
                organization: organization
            }
        ))
    )
)

(define-public (revoke-staff (staff-member principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-staff
            { staff-member: staff-member }
            {
                role: "revoked",
                authorized: false,
                organization: ""
            }
        ))
    )
)

;; Athlete management

(define-public (register-athlete
    (name (string-ascii 100))
    (sport (string-ascii 50))
    (position (string-ascii 50))
    (team (string-ascii 100))
    (age uint)
)
    (let
        (
            (athlete-id (+ (var-get athlete-id-nonce) u1))
        )
        (asserts! (is-staff-authorized tx-sender) err-unauthorized)
        
        (map-set athletes
            { athlete-id: athlete-id }
            {
                name: name,
                sport: sport,
                position: position,
                team: team,
                age: age,
                registered-at: stacks-block-height,
                status: u1
            }
        )
        
        (var-set athlete-id-nonce athlete-id)
        (ok athlete-id)
    )
)

;; Injury reporting

(define-public (report-injury
    (athlete-id uint)
    (injury-type (string-ascii 100))
    (body-part (string-ascii 50))
    (severity uint)
    (description (string-utf8 500))
    (is-concussion bool)
)
    (let
        (
            (injury-id (+ (var-get injury-id-nonce) u1))
            (athlete (unwrap! (map-get? athletes { athlete-id: athlete-id }) err-not-found))
        )
        (asserts! (is-staff-authorized tx-sender) err-unauthorized)
        (asserts! (and (>= severity u1) (<= severity u4)) err-invalid-severity)
        
        (map-set injuries
            { injury-id: injury-id }
            {
                athlete-id: athlete-id,
                injury-type: injury-type,
                body-part: body-part,
                severity: severity,
                occurred-at: stacks-block-height,
                description: description,
                status: u1,
                reported-by: tx-sender,
                is-concussion: is-concussion
            }
        )
        
        ;; Update athlete statistics
        (match (map-get? athlete-injury-stats { athlete-id: athlete-id })
            stats
                (map-set athlete-injury-stats
                    { athlete-id: athlete-id }
                    {
                        total-injuries: (+ (get total-injuries stats) u1),
                        concussions: (if is-concussion (+ (get concussions stats) u1) (get concussions stats)),
                        severe-injuries: (if (>= severity u3) (+ (get severe-injuries stats) u1) (get severe-injuries stats)),
                        days-missed: (get days-missed stats),
                        last-injury: stacks-block-height
                    }
                )
            (map-set athlete-injury-stats
                { athlete-id: athlete-id }
                {
                    total-injuries: u1,
                    concussions: (if is-concussion u1 u0),
                    severe-injuries: (if (>= severity u3) u1 u0),
                    days-missed: u0,
                    last-injury: stacks-block-height
                }
            )
        )
        
        ;; Update sport statistics
        (match (map-get? sport-statistics { sport: (get sport athlete) })
            sport-stats
                (map-set sport-statistics
                    { sport: (get sport athlete) }
                    {
                        total-injuries: (+ (get total-injuries sport-stats) u1),
                        concussions: (if is-concussion (+ (get concussions sport-stats) u1) (get concussions sport-stats)),
                        average-severity: (get average-severity sport-stats),
                        most-common-injury: (get most-common-injury sport-stats)
                    }
                )
            (map-set sport-statistics
                { sport: (get sport athlete) }
                {
                    total-injuries: u1,
                    concussions: (if is-concussion u1 u0),
                    average-severity: severity,
                    most-common-injury: injury-type
                }
            )
        )
        
        (var-set injury-id-nonce injury-id)
        (ok injury-id)
    )
)

;; Concussion protocol management

(define-public (start-concussion-protocol
    (injury-id uint)
    (baseline-score uint)
)
    (let
        (
            (protocol-id (+ (var-get protocol-id-nonce) u1))
            (injury (unwrap! (map-get? injuries { injury-id: injury-id }) err-not-found))
        )
        (asserts! (is-staff-authorized tx-sender) err-unauthorized)
        (asserts! (get is-concussion injury) err-not-found)
        
        (map-set concussion-protocols
            { protocol-id: protocol-id }
            {
                injury-id: injury-id,
                athlete-id: (get athlete-id injury),
                current-stage: u1,
                baseline-score: baseline-score,
                started-at: stacks-block-height,
                last-updated: stacks-block-height,
                symptoms: u"Initial assessment",
                cleared: false
            }
        )
        
        (var-set protocol-id-nonce protocol-id)
        (ok protocol-id)
    )
)

(define-public (update-protocol-stage (protocol-id uint) (new-stage uint) (symptoms (string-utf8 300)))
    (let
        (
            (protocol (unwrap! (map-get? concussion-protocols { protocol-id: protocol-id }) err-not-found))
        )
        (asserts! (is-staff-authorized tx-sender) err-unauthorized)
        (asserts! (and (>= new-stage u1) (<= new-stage u5)) err-invalid-status)
        
        (ok (map-set concussion-protocols
            { protocol-id: protocol-id }
            (merge protocol {
                current-stage: new-stage,
                last-updated: stacks-block-height,
                symptoms: symptoms,
                cleared: (is-eq new-stage u5)
            })
        ))
    )
)

;; Recovery tracking

(define-public (log-recovery-progress
    (injury-id uint)
    (symptoms (string-utf8 300))
    (pain-level uint)
    (mobility-score uint)
    (notes (string-utf8 400))
)
    (let
        (
            (log-count (default-to u0 (get count (map-get? recovery-log-count { injury-id: injury-id }))))
            (injury (unwrap! (map-get? injuries { injury-id: injury-id }) err-not-found))
        )
        (asserts! (is-staff-authorized tx-sender) err-unauthorized)
        
        (map-set recovery-logs
            { injury-id: injury-id, log-index: log-count }
            {
                log-date: stacks-block-height,
                symptoms: symptoms,
                pain-level: pain-level,
                mobility-score: mobility-score,
                notes: notes,
                logged-by: tx-sender
            }
        )
        
        (map-set recovery-log-count
            { injury-id: injury-id }
            { count: (+ log-count u1) }
        )
        
        (ok true)
    )
)

;; Return-to-play clearance

(define-public (request-clearance
    (injury-id uint)
    (restrictions (string-utf8 300))
)
    (let
        (
            (clearance-id (+ (var-get clearance-id-nonce) u1))
            (injury (unwrap! (map-get? injuries { injury-id: injury-id }) err-not-found))
        )
        (asserts! (is-staff-authorized tx-sender) err-unauthorized)
        
        (map-set clearances
            { clearance-id: clearance-id }
            {
                injury-id: injury-id,
                athlete-id: (get athlete-id injury),
                requested-by: tx-sender,
                requested-at: stacks-block-height,
                physician-approved: false,
                trainer-approved: false,
                coach-approved: false,
                final-status: u1,
                restrictions: restrictions,
                cleared-at: none
            }
        )
        
        (var-set clearance-id-nonce clearance-id)
        (ok clearance-id)
    )
)

(define-public (approve-clearance-physician (clearance-id uint))
    (let
        (
            (clearance (unwrap! (map-get? clearances { clearance-id: clearance-id }) err-not-found))
        )
        (asserts! (is-staff-authorized tx-sender) err-unauthorized)
        
        (ok (map-set clearances
            { clearance-id: clearance-id }
            (merge clearance { physician-approved: true })
        ))
    )
)

(define-public (approve-clearance-trainer (clearance-id uint))
    (let
        (
            (clearance (unwrap! (map-get? clearances { clearance-id: clearance-id }) err-not-found))
        )
        (asserts! (is-staff-authorized tx-sender) err-unauthorized)
        
        (ok (map-set clearances
            { clearance-id: clearance-id }
            (merge clearance { trainer-approved: true })
        ))
    )
)

(define-public (approve-clearance-coach (clearance-id uint))
    (let
        (
            (clearance (unwrap! (map-get? clearances { clearance-id: clearance-id }) err-not-found))
        )
        (asserts! (is-staff-authorized tx-sender) err-unauthorized)
        
        (ok (map-set clearances
            { clearance-id: clearance-id }
            (merge clearance { coach-approved: true })
        ))
    )
)

(define-public (finalize-clearance (clearance-id uint))
    (let
        (
            (clearance (unwrap! (map-get? clearances { clearance-id: clearance-id }) err-not-found))
            (injury (unwrap! (map-get? injuries { injury-id: (get injury-id clearance) }) err-not-found))
        )
        (asserts! (is-staff-authorized tx-sender) err-unauthorized)
        (asserts! (get physician-approved clearance) err-not-cleared)
        (asserts! (get trainer-approved clearance) err-not-cleared)
        (asserts! (get coach-approved clearance) err-not-cleared)
        
        ;; Update clearance
        (map-set clearances
            { clearance-id: clearance-id }
            (merge clearance {
                final-status: u2,
                cleared-at: (some stacks-block-height)
            })
        )
        
        ;; Update injury status
        (map-set injuries
            { injury-id: (get injury-id clearance) }
            (merge injury { status: u3 })
        )
        
        (ok true)
    )
)

(define-public (update-injury-status (injury-id uint) (new-status uint))
    (let
        (
            (injury (unwrap! (map-get? injuries { injury-id: injury-id }) err-not-found))
        )
        (asserts! (is-staff-authorized tx-sender) err-unauthorized)
        (asserts! (and (>= new-status u1) (<= new-status u4)) err-invalid-status)
        
        (ok (map-set injuries
            { injury-id: injury-id }
            (merge injury { status: new-status })
        ))
    )
)

