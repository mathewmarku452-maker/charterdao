;; Charter DAO Constitution Contract
;; A comprehensive system for managing DAO constitutional articles and amendments
;; This contract enables democratic governance through structured amendment processes

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_INVALID_PROPOSAL (err u101))
(define-constant ERR_VOTING_PERIOD_ACTIVE (err u102))
(define-constant ERR_VOTING_PERIOD_ENDED (err u103))
(define-constant ERR_INSUFFICIENT_QUORUM (err u104))
(define-constant ERR_AMENDMENT_FAILED (err u105))
(define-constant ERR_ARTICLE_NOT_FOUND (err u106))
(define-constant ERR_ALREADY_VOTED (err u107))
(define-constant ERR_INVALID_MEMBER (err u108))

;; Data Variables
(define-data-var next-article-id uint u1)
(define-data-var next-amendment-id uint u1)
(define-data-var total-members uint u0)
(define-data-var quorum-percentage uint u51) ;; 51% quorum required
(define-data-var amendment-threshold uint u67) ;; 67% approval needed
(define-data-var voting-period uint u1440) ;; ~10 days in blocks (144 blocks/day)

;; Data Maps
(define-map constitutional-articles uint {
    title: (string-ascii 256),
    content: (string-ascii 2048),
    category: (string-ascii 128),
    created-at: uint,
    created-by: principal,
    version: uint,
    active: bool
})

(define-map article-history uint (list 50 uint)) ;; Track amendment history

(define-map amendment-proposals uint {
    article-id: uint,
    new-title: (string-ascii 256),
    new-content: (string-ascii 2048),
    new-category: (string-ascii 128),
    proposed-by: principal,
    proposed-at: uint,
    voting-ends-at: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    status: (string-ascii 32), ;; "pending", "approved", "rejected", "executed"
    executed-at: (optional uint)
})

(define-map member-registry principal {
    joined-at: uint,
    voting-power: uint,
    active: bool,
    role: (string-ascii 64)
})

(define-map amendment-votes { amendment-id: uint, voter: principal } {
    vote: bool, ;; true for yes, false for no
    voting-power: uint,
    voted-at: uint
})

(define-map governance-params (string-ascii 32) uint)

;; Initialize governance parameters
(map-set governance-params "min-proposal-deposit" u1000000) ;; 1 STX
(map-set governance-params "execution-delay" u144) ;; 1 day delay

;; Read-only functions

(define-read-only (get-article (article-id uint))
    (map-get? constitutional-articles article-id)
)

(define-read-only (get-article-history (article-id uint))
    (default-to (list) (map-get? article-history article-id))
)

(define-read-only (get-amendment (amendment-id uint))
    (map-get? amendment-proposals amendment-id)
)

(define-read-only (get-member-info (member principal))
    (map-get? member-registry member)
)

(define-read-only (get-vote (amendment-id uint) (voter principal))
    (map-get? amendment-votes { amendment-id: amendment-id, voter: voter })
)

(define-read-only (get-governance-param (param (string-ascii 32)))
    (map-get? governance-params param)
)

(define-read-only (get-contract-info)
    {
        total-articles: (- (var-get next-article-id) u1),
        total-amendments: (- (var-get next-amendment-id) u1),
        total-members: (var-get total-members),
        quorum-percentage: (var-get quorum-percentage),
        amendment-threshold: (var-get amendment-threshold),
        voting-period: (var-get voting-period)
    }
)

(define-read-only (calculate-quorum)
    (/ (* (var-get total-members) (var-get quorum-percentage)) u100)
)

(define-read-only (is-quorum-met (total-votes uint))
    (>= total-votes (calculate-quorum))
)

(define-read-only (is-amendment-approved (votes-for uint) (total-votes uint))
    (>= (/ (* votes-for u100) total-votes) (var-get amendment-threshold))
)

;; Public functions

;; Member management
(define-public (register-member (member principal) (voting-power uint) (role (string-ascii 64)))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (is-none (map-get? member-registry member)) (err u109))
        (map-set member-registry member {
            joined-at: u0,
            voting-power: voting-power,
            active: true,
            role: role
        })
        (var-set total-members (+ (var-get total-members) u1))
        (ok true)
    )
)

(define-public (update-member-status (member principal) (active bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (match (map-get? member-registry member)
            member-info
            (begin
                (map-set member-registry member
                    (merge member-info { active: active })
                )
                (if active
                    (var-set total-members (+ (var-get total-members) u1))
                    (var-set total-members (- (var-get total-members) u1))
                )
                (ok true)
            )
            ERR_INVALID_MEMBER
        )
    )
)

;; Article management
(define-public (create-article (title (string-ascii 256)) (content (string-ascii 2048)) (category (string-ascii 128)))
    (let
        (
            (article-id (var-get next-article-id))
            (member-info (unwrap! (map-get? member-registry tx-sender) ERR_INVALID_MEMBER))
        )
        (asserts! (get active member-info) ERR_NOT_AUTHORIZED)
        (map-set constitutional-articles article-id {
            title: title,
            content: content,
            category: category,
            created-at: u0,
            created-by: tx-sender,
            version: u1,
            active: true
        })
        (map-set article-history article-id (list article-id))
        (var-set next-article-id (+ article-id u1))
        (ok article-id)
    )
)

;; Amendment proposal system
(define-public (propose-amendment 
    (article-id uint) 
    (new-title (string-ascii 256)) 
    (new-content (string-ascii 2048)) 
    (new-category (string-ascii 128))
)
    (let
        (
            (amendment-id (var-get next-amendment-id))
            (member-info (unwrap! (map-get? member-registry tx-sender) ERR_INVALID_MEMBER))
            (voting-ends (+ u0 (var-get voting-period)))
        )
        (asserts! (get active member-info) ERR_NOT_AUTHORIZED)
        (asserts! (is-some (map-get? constitutional-articles article-id)) ERR_ARTICLE_NOT_FOUND)
        
        (map-set amendment-proposals amendment-id {
            article-id: article-id,
            new-title: new-title,
            new-content: new-content,
            new-category: new-category,
            proposed-by: tx-sender,
            proposed-at: u0,
            voting-ends-at: voting-ends,
            votes-for: u0,
            votes-against: u0,
            total-votes: u0,
            status: "pending",
            executed-at: none
        })
        (var-set next-amendment-id (+ amendment-id u1))
        (ok amendment-id)
    )
)

;; Voting system
(define-public (vote-on-amendment (amendment-id uint) (support bool))
    (let
        (
            (amendment (unwrap! (map-get? amendment-proposals amendment-id) ERR_INVALID_PROPOSAL))
            (member-info (unwrap! (map-get? member-registry tx-sender) ERR_INVALID_MEMBER))
            (vote-key { amendment-id: amendment-id, voter: tx-sender })
        )
        (asserts! (get active member-info) ERR_INVALID_MEMBER)
        (asserts! (< u0 (get voting-ends-at amendment)) ERR_VOTING_PERIOD_ENDED)
        (asserts! (is-none (map-get? amendment-votes vote-key)) ERR_ALREADY_VOTED)
        (asserts! (is-eq (get status amendment) "pending") ERR_INVALID_PROPOSAL)
        
        ;; Record vote
        (map-set amendment-votes vote-key {
            vote: support,
            voting-power: (get voting-power member-info),
            voted-at: u0
        })
        
        ;; Update amendment totals
        (map-set amendment-proposals amendment-id
            (merge amendment {
                votes-for: (if support 
                              (+ (get votes-for amendment) (get voting-power member-info))
                              (get votes-for amendment)),
                votes-against: (if support
                                 (get votes-against amendment)
                                 (+ (get votes-against amendment) (get voting-power member-info))),
                total-votes: (+ (get total-votes amendment) (get voting-power member-info))
            })
        )
        (ok true)
    )
)

;; Amendment execution
(define-public (execute-amendment (amendment-id uint))
    (let
        (
            (amendment (unwrap! (map-get? amendment-proposals amendment-id) ERR_INVALID_PROPOSAL))
            (article-id (get article-id amendment))
            (current-article (unwrap! (map-get? constitutional-articles article-id) ERR_ARTICLE_NOT_FOUND))
        )
        (asserts! (>= u0 (get voting-ends-at amendment)) ERR_VOTING_PERIOD_ACTIVE)
        (asserts! (is-eq (get status amendment) "pending") ERR_INVALID_PROPOSAL)
        (asserts! (is-quorum-met (get total-votes amendment)) ERR_INSUFFICIENT_QUORUM)
        (asserts! (is-amendment-approved (get votes-for amendment) (get total-votes amendment)) ERR_AMENDMENT_FAILED)
        
        ;; Update article
        (map-set constitutional-articles article-id
            (merge current-article {
                title: (get new-title amendment),
                content: (get new-content amendment),
                category: (get new-category amendment),
                version: (+ (get version current-article) u1)
            })
        )
        
        ;; Update amendment history
        (match (map-get? article-history article-id)
            history
            (map-set article-history article-id
                (unwrap! (as-max-len? (append history amendment-id) u50) (err u110))
            )
            (map-set article-history article-id (list amendment-id))
        )
        
        ;; Mark amendment as executed
        (map-set amendment-proposals amendment-id
            (merge amendment {
                status: "approved",
                executed-at: (some u0)
            })
        )
        (ok true)
    )
)

;; Administrative functions
(define-public (update-governance-param (param (string-ascii 32)) (value uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (map-set governance-params param value)
        (ok true)
    )
)

(define-public (emergency-pause-amendment (amendment-id uint))
    (let
        (
            (amendment (unwrap! (map-get? amendment-proposals amendment-id) ERR_INVALID_PROPOSAL))
        )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (map-set amendment-proposals amendment-id
            (merge amendment { status: "rejected" })
        )
        (ok true)
    )
)

;; Initialize contract with founding articles
(define-public (initialize-constitution)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (var-get next-article-id) u1) (err u111))
        
        ;; Create founding article
        (try! (create-article 
            "Charter DAO Founding Principles"
            "This DAO operates on principles of transparency, democratic governance, and collective decision-making. All constitutional changes require community consensus through structured amendment processes. Members have equal participation rights in governance matters affecting the organization's direction and policies."
            "Founding Principles"
        ))
        
        (ok true)
    )
)

