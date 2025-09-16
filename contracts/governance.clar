;; Charter DAO Governance Contract
;; Advanced governance system for proposal lifecycle management and community decision-making
;; This contract handles general proposals, voting mechanisms, and administrative functions

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u200))
(define-constant ERR_INVALID_PROPOSAL (err u201))
(define-constant ERR_VOTING_ACTIVE (err u202))
(define-constant ERR_VOTING_ENDED (err u203))
(define-constant ERR_INSUFFICIENT_QUORUM (err u204))
(define-constant ERR_PROPOSAL_FAILED (err u205))
(define-constant ERR_ALREADY_VOTED (err u206))
(define-constant ERR_INVALID_MEMBER (err u207))
(define-constant ERR_INSUFFICIENT_DEPOSIT (err u208))
(define-constant ERR_PROPOSAL_EXECUTED (err u209))
(define-constant ERR_EXECUTION_DELAY_ACTIVE (err u210))

;; Data Variables
(define-data-var next-proposal-id uint u1)
(define-data-var treasury-balance uint u0)
(define-data-var proposal-deposit uint u1000000) ;; 1 STX minimum deposit
(define-data-var execution-delay uint u144) ;; 1 day execution delay
(define-data-var voting-duration uint u1008) ;; 1 week voting period
(define-data-var quorum-threshold uint u40) ;; 40% participation required
(define-data-var approval-threshold uint u60) ;; 60% approval required

;; Proposal categories
(define-data-var valid-categories (list 10 (string-ascii 64)) 
    (list "treasury" "membership" "governance" "operations" "emergency" "partnerships" "development" "community" "marketing" "legal")
)

;; Data Maps
(define-map governance-proposals uint {
    title: (string-ascii 256),
    description: (string-ascii 4096),
    category: (string-ascii 64),
    proposed-by: principal,
    proposed-at: uint,
    voting-starts-at: uint,
    voting-ends-at: uint,
    execution-delay-ends: uint,
    votes-for: uint,
    votes-against: uint,
    votes-abstain: uint,
    total-votes: uint,
    status: (string-ascii 32), ;; "pending", "active", "passed", "failed", "executed", "cancelled"
    executed-at: (optional uint),
    deposit-amount: uint,
    treasury-request: (optional uint)
})

(define-map proposal-actions uint (list 10 {
    action-type: (string-ascii 64),
    target: (optional principal),
    amount: (optional uint),
    data: (optional (string-ascii 512))
}))

(define-map member-votes { proposal-id: uint, voter: principal } {
    vote-type: (string-ascii 16), ;; "for", "against", "abstain"
    voting-power: uint,
    voted-at: uint,
    reason: (optional (string-ascii 512))
})

(define-map member-reputation principal {
    proposals-created: uint,
    votes-cast: uint,
    participation-score: uint,
    reputation-points: uint,
    last-active: uint
})

(define-map governance-settings (string-ascii 32) uint)

(define-map delegation principal principal) ;; delegator -> delegate
(define-map delegate-power principal uint) ;; delegate -> total delegated power

;; Emergency council for critical decisions
(define-map emergency-council principal bool)
(define-data-var council-size uint u0)

;; Initialize governance settings
(map-set governance-settings "min-voting-power" u1)
(map-set governance-settings "max-proposal-actions" u10)
(map-set governance-settings "proposal-cooldown" u72) ;; 12 hours between proposals

;; Read-only functions

(define-read-only (get-proposal (proposal-id uint))
    (map-get? governance-proposals proposal-id)
)

(define-read-only (get-proposal-actions (proposal-id uint))
    (default-to (list) (map-get? proposal-actions proposal-id))
)

(define-read-only (get-member-vote (proposal-id uint) (voter principal))
    (map-get? member-votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-member-reputation (member principal))
    (default-to 
        { proposals-created: u0, votes-cast: u0, participation-score: u0, reputation-points: u0, last-active: u0 }
        (map-get? member-reputation member)
    )
)

(define-read-only (get-governance-setting (setting (string-ascii 32)))
    (map-get? governance-settings setting)
)

(define-read-only (get-delegation (delegator principal))
    (map-get? delegation delegator)
)

(define-read-only (get-delegate-power (delegate principal))
    (default-to u0 (map-get? delegate-power delegate))
)

(define-read-only (is-emergency-council-member (member principal))
    (default-to false (map-get? emergency-council member))
)

(define-read-only (get-contract-stats)
    {
        total-proposals: (- (var-get next-proposal-id) u1),
        treasury-balance: (var-get treasury-balance),
        proposal-deposit: (var-get proposal-deposit),
        execution-delay: (var-get execution-delay),
        voting-duration: (var-get voting-duration),
        quorum-threshold: (var-get quorum-threshold),
        approval-threshold: (var-get approval-threshold),
        council-size: (var-get council-size)
    }
)

(define-read-only (calculate-required-quorum)
    ;; This would ideally reference the constitution contract's member count
    ;; For now, using a fixed calculation
    (/ (* u100 (var-get quorum-threshold)) u100) ;; Simplified calculation
)

(define-read-only (is-proposal-executable (proposal-id uint))
    (match (map-get? governance-proposals proposal-id)
        proposal
        (and
            (is-eq (get status proposal) "passed")
            (>= u0 (get execution-delay-ends proposal))
            (is-none (get executed-at proposal))
        )
        false
    )
)

(define-read-only (get-voting-power (member principal))
    ;; This would ideally reference the constitution contract
    ;; For now, returning a default value
    u1
)

;; Public functions

;; Proposal creation and management
(define-public (create-proposal 
    (title (string-ascii 256))
    (description (string-ascii 4096))
    (category (string-ascii 64))
    (actions (list 10 {
        action-type: (string-ascii 64),
        target: (optional principal),
        amount: (optional uint),
        data: (optional (string-ascii 512))
    }))
    (treasury-request (optional uint))
)
    (let
        (
            (proposal-id (var-get next-proposal-id))
            (voting-starts (+ u0 u144)) ;; 1 day review period
            (voting-ends (+ voting-starts (var-get voting-duration)))
            (execution-delay-ends (+ voting-ends (var-get execution-delay)))
            (deposit (var-get proposal-deposit))
        )
        ;; Validate category
        (asserts! (is-some (index-of (var-get valid-categories) category)) (err u211))
        
        ;; Check deposit (simplified - would normally use STX transfer)
        (asserts! (>= deposit (var-get proposal-deposit)) ERR_INSUFFICIENT_DEPOSIT)
        
        ;; Create proposal
        (map-set governance-proposals proposal-id {
            title: title,
            description: description,
            category: category,
            proposed-by: tx-sender,
            proposed-at: u0,
            voting-starts-at: voting-starts,
            voting-ends-at: voting-ends,
            execution-delay-ends: execution-delay-ends,
            votes-for: u0,
            votes-against: u0,
            votes-abstain: u0,
            total-votes: u0,
            status: "pending",
            executed-at: none,
            deposit-amount: deposit,
            treasury-request: treasury-request
        })
        
        ;; Store proposal actions
        (map-set proposal-actions proposal-id actions)
        
        ;; Update member reputation
        (update-member-reputation tx-sender "proposal-created")
        
        (var-set next-proposal-id (+ proposal-id u1))
        (ok proposal-id)
    )
)

;; Voting system
(define-public (cast-vote (proposal-id uint) (vote-type (string-ascii 16)) (reason (optional (string-ascii 512))))
    (let
        (
            (proposal (unwrap! (map-get? governance-proposals proposal-id) ERR_INVALID_PROPOSAL))
            (vote-key { proposal-id: proposal-id, voter: tx-sender })
            (voting-power (get-voting-power tx-sender))
        )
        ;; Validate voting period
        (asserts! (>= u0 (get voting-starts-at proposal)) (err u212))
        (asserts! (< u0 (get voting-ends-at proposal)) ERR_VOTING_ENDED)
        
        ;; Check if already voted
        (asserts! (is-none (map-get? member-votes vote-key)) ERR_ALREADY_VOTED)
        
        ;; Validate vote type
        (asserts! (or (is-eq vote-type "for") (or (is-eq vote-type "against") (is-eq vote-type "abstain"))) (err u213))
        
        ;; Record vote
        (map-set member-votes vote-key {
            vote-type: vote-type,
            voting-power: voting-power,
            voted-at: u0,
            reason: reason
        })
        
        ;; Update proposal vote counts
        (map-set governance-proposals proposal-id
            (merge proposal {
                votes-for: (if (is-eq vote-type "for")
                             (+ (get votes-for proposal) voting-power)
                             (get votes-for proposal)),
                votes-against: (if (is-eq vote-type "against")
                                 (+ (get votes-against proposal) voting-power)
                                 (get votes-against proposal)),
                votes-abstain: (if (is-eq vote-type "abstain")
                                 (+ (get votes-abstain proposal) voting-power)
                                 (get votes-abstain proposal)),
                total-votes: (+ (get total-votes proposal) voting-power),
                status: (if (>= u0 (get voting-starts-at proposal)) "active" (get status proposal))
            })
        )
        
        ;; Update member reputation
        (update-member-reputation tx-sender "vote-cast")
        
        (ok true)
    )
)

;; Proposal finalization
(define-public (finalize-proposal (proposal-id uint))
    (let
        (
            (proposal (unwrap! (map-get? governance-proposals proposal-id) ERR_INVALID_PROPOSAL))
            (total-votes (get total-votes proposal))
            (votes-for (get votes-for proposal))
            (quorum-met (>= total-votes (calculate-required-quorum)))
            (approval-met (>= (/ (* votes-for u100) total-votes) (var-get approval-threshold)))
        )
        ;; Check voting has ended
        (asserts! (>= u0 (get voting-ends-at proposal)) ERR_VOTING_ACTIVE)
        (asserts! (or (is-eq (get status proposal) "active") (is-eq (get status proposal) "pending")) ERR_PROPOSAL_EXECUTED)
        
        ;; Determine outcome
        (let
            (
                (new-status (if (and quorum-met approval-met) "passed" "failed"))
            )
            (map-set governance-proposals proposal-id
                (merge proposal { status: new-status })
            )
            (ok new-status)
        )
    )
)

;; Proposal execution
(define-public (execute-proposal (proposal-id uint))
    (let
        (
            (proposal (unwrap! (map-get? governance-proposals proposal-id) ERR_INVALID_PROPOSAL))
        )
        ;; Validate execution conditions
        (asserts! (is-eq (get status proposal) "passed") ERR_PROPOSAL_FAILED)
        (asserts! (>= u0 (get execution-delay-ends proposal)) ERR_EXECUTION_DELAY_ACTIVE)
        (asserts! (is-none (get executed-at proposal)) ERR_PROPOSAL_EXECUTED)
        
        ;; Mark as executed
        (map-set governance-proposals proposal-id
            (merge proposal {
                status: "executed",
                executed-at: (some u0)
            })
        )
        
        ;; Execute actions would go here
        ;; For now, just marking as executed
        
        (ok true)
    )
)

;; Delegation system
(define-public (delegate-voting-power (delegate principal))
    (let
        (
            (current-power (get-voting-power tx-sender))
            (current-delegate-power (get-delegate-power delegate))
        )
        ;; Remove existing delegation if any
        (match (map-get? delegation tx-sender)
            old-delegate
            (map-set delegate-power old-delegate
                (- (get-delegate-power old-delegate) current-power)
            )
            true ;; No existing delegation
        )
        
        ;; Set new delegation
        (map-set delegation tx-sender delegate)
        (map-set delegate-power delegate (+ current-delegate-power current-power))
        
        (ok true)
    )
)

(define-public (revoke-delegation)
    (match (map-get? delegation tx-sender)
        delegate
        (let
            (
                (current-power (get-voting-power tx-sender))
                (current-delegate-power-value (get-delegate-power delegate))
            )
            (map-delete delegation tx-sender)
            (map-set delegate-power delegate (- current-delegate-power-value current-power))
            (ok true)
        )
        (err u214) ;; No delegation to revoke
    )
)

;; Emergency council functions
(define-public (add-council-member (member principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (not (is-emergency-council-member member)) (err u215))
        (map-set emergency-council member true)
        (var-set council-size (+ (var-get council-size) u1))
        (ok true)
    )
)

(define-public (remove-council-member (member principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (is-emergency-council-member member) (err u216))
        (map-delete emergency-council member)
        (var-set council-size (- (var-get council-size) u1))
        (ok true)
    )
)

(define-public (emergency-pause-proposal (proposal-id uint))
    (let
        (
            (proposal (unwrap! (map-get? governance-proposals proposal-id) ERR_INVALID_PROPOSAL))
        )
        (asserts! (is-emergency-council-member tx-sender) ERR_NOT_AUTHORIZED)
        (map-set governance-proposals proposal-id
            (merge proposal { status: "cancelled" })
        )
        (ok true)
    )
)

;; Administrative functions
(define-public (update-governance-parameter (param (string-ascii 32)) (value uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        
        ;; Update based on parameter type
        (if (is-eq param "proposal-deposit")
            (var-set proposal-deposit value)
            (if (is-eq param "execution-delay")
                (var-set execution-delay value)
                (if (is-eq param "voting-duration")
                    (var-set voting-duration value)
                    (if (is-eq param "quorum-threshold")
                        (var-set quorum-threshold value)
                        (if (is-eq param "approval-threshold")
                            (var-set approval-threshold value)
                            (map-set governance-settings param value)
                        )
                    )
                )
            )
        )
        (ok true)
    )
)

;; Private helper functions
(define-private (update-member-reputation (member principal) (action (string-ascii 32)))
    (let
        (
            (current-rep (get-member-reputation member))
        )
        (map-set member-reputation member
            (merge current-rep {
                proposals-created: (if (is-eq action "proposal-created")
                                     (+ (get proposals-created current-rep) u1)
                                     (get proposals-created current-rep)),
                votes-cast: (if (is-eq action "vote-cast")
                              (+ (get votes-cast current-rep) u1)
                              (get votes-cast current-rep)),
                participation-score: (+ (get participation-score current-rep) u1),
                reputation-points: (+ (get reputation-points current-rep) 
                                    (if (is-eq action "proposal-created") u5 u1)),
                last-active: u0
            })
        )
    )
)

