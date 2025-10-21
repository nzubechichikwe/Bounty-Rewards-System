;; Task Bounty Platform Smart Contract
;; A decentralized platform for creating and completing task-based bounties
;; Initiators fund tasks with STX rewards, and solvers can claim rewards upon completion
;; Features include dispute resolution and bounty extensions with additional funding

;; Contract owner definition
(define-constant contract-owner tx-sender)

;; Error code constants
(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-INVALID-COMPENSATION-AMOUNT (err u101))
(define-constant ERR-INSUFFICIENT-FUNDS (err u102))
(define-constant ERR-BOUNTY-NOT-FOUND (err u103))
(define-constant ERR-BOUNTY-NOT-AVAILABLE (err u104))
(define-constant ERR-BOUNTY-ALREADY-CLAIMED (err u105))
(define-constant ERR-CANNOT-CLAIM-OWN-BOUNTY (err u106))
(define-constant ERR-INVALID-BOUNTY-IDENTIFIER (err u107))
(define-constant ERR-EMPTY-DESCRIPTION (err u108))
(define-constant ERR-DISPUTE-ALREADY-EXISTS (err u109))
(define-constant ERR-NO-ACTIVE-DISPUTE (err u110))
(define-constant ERR-BOUNTY-NOT-CLAIMED (err u111))
(define-constant ERR-INVALID-EXTENSION-AMOUNT (err u112))

;; Counter for tracking total bounties created
(define-data-var total-bounties-created uint u0)

;; Storage map for bounty records
(define-map bounty-registry
  { bounty-identifier: uint }
  {
    creator-address: principal,
    task-description: (string-utf8 256),
    reward-amount: uint,
    available-for-claiming: bool,
    completed-by: (optional principal),
    timestamp-created: uint,
    timestamp-completed: (optional uint),
    has-active-dispute: bool,
    dispute-reason: (optional (string-utf8 256))
  }
)

;; Storage map for tracking user statistics
(define-map user-statistics
  { user-address: principal }
  {
    bounties-created: uint,
    bounties-completed: uint,
    total-earned: uint,
    total-spent: uint
  }
)

;; Verify if caller is the contract owner
(define-private (verify-contract-ownership)
  (is-eq tx-sender contract-owner)
)

;; Retrieve current blockchain timestamp
(define-private (get-current-timestamp)
  (unwrap-panic (get-block-info? time (- block-height u1)))
)

;; Validate bounty identifier exists
(define-private (validate-bounty-exists (bounty-id uint))
  (< bounty-id (var-get total-bounties-created))
)

;; Validate description is not empty
(define-private (validate-description-not-empty (description (string-utf8 256)))
  (> (len description) u0)
)

;; Update user statistics helper function
(define-private (update-user-stats (user-address principal) (created uint) (completed uint) (earned uint) (spent uint))
  (let
    (
      (current-stats (default-to 
        { bounties-created: u0, bounties-completed: u0, total-earned: u0, total-spent: u0 }
        (map-get? user-statistics { user-address: user-address })
      ))
    )
    (map-set user-statistics
      { user-address: user-address }
      {
        bounties-created: (+ (get bounties-created current-stats) created),
        bounties-completed: (+ (get bounties-completed current-stats) completed),
        total-earned: (+ (get total-earned current-stats) earned),
        total-spent: (+ (get total-spent current-stats) spent)
      }
    )
  )
)

;; Create a new bounty task with STX compensation
;; @param task-description: Description of the task to be completed
;; @param reward-amount: Amount of STX to be paid to the solver
;; @returns: The unique identifier for the created bounty
(define-public (create-bounty (task-description (string-utf8 256)) (reward-amount uint))
  (let
    (
      (new-bounty-id (var-get total-bounties-created))
      (creation-timestamp (get-current-timestamp))
    )
    ;; Validate description is not empty
    (asserts! (validate-description-not-empty task-description) ERR-EMPTY-DESCRIPTION)
    ;; Validate reward amount is positive
    (asserts! (> reward-amount u0) ERR-INVALID-COMPENSATION-AMOUNT)
    ;; Verify creator has sufficient balance
    (asserts! (>= (stx-get-balance tx-sender) reward-amount) ERR-INSUFFICIENT-FUNDS)
    
    ;; Transfer reward amount to contract escrow
    (try! (stx-transfer? reward-amount tx-sender (as-contract tx-sender)))
    
    ;; Store bounty details in registry
    (map-set bounty-registry
      { bounty-identifier: new-bounty-id }
      {
        creator-address: tx-sender,
        task-description: task-description,
        reward-amount: reward-amount,
        available-for-claiming: true,
        completed-by: none,
        timestamp-created: creation-timestamp,
        timestamp-completed: none,
        has-active-dispute: false,
        dispute-reason: none
      }
    )
    
    ;; Update creator statistics
    (update-user-stats tx-sender u1 u0 u0 reward-amount)
    
    ;; Increment bounty counter
    (var-set total-bounties-created (+ new-bounty-id u1))
    (ok new-bounty-id)
  )
)

;; Claim and complete a bounty to receive the reward
;; @param bounty-id: The unique identifier of the bounty to claim
;; @returns: Success status as boolean
(define-public (claim-bounty-reward (bounty-id uint))
  (let
    (
      (bounty-record (unwrap! (map-get? bounty-registry { bounty-identifier: bounty-id }) ERR-BOUNTY-NOT-FOUND))
      (completion-timestamp (get-current-timestamp))
    )
    ;; Validate bounty identifier is valid
    (asserts! (validate-bounty-exists bounty-id) ERR-INVALID-BOUNTY-IDENTIFIER)
    ;; Check bounty is still available
    (asserts! (get available-for-claiming bounty-record) ERR-BOUNTY-NOT-AVAILABLE)
    ;; Verify bounty hasn't been claimed yet
    (asserts! (is-none (get completed-by bounty-record)) ERR-BOUNTY-ALREADY-CLAIMED)
    ;; Prevent creator from claiming their own bounty
    (asserts! (not (is-eq tx-sender (get creator-address bounty-record))) ERR-CANNOT-CLAIM-OWN-BOUNTY)
    
    ;; Transfer reward from contract to solver
    (try! (as-contract (stx-transfer? (get reward-amount bounty-record) tx-sender tx-sender)))
    
    ;; Update bounty record with completion details
    (map-set bounty-registry
      { bounty-identifier: bounty-id }
      (merge bounty-record {
        available-for-claiming: false,
        completed-by: (some tx-sender),
        timestamp-completed: (some completion-timestamp)
      })
    )
    
    ;; Update solver statistics
    (update-user-stats tx-sender u0 u1 (get reward-amount bounty-record) u0)
    
    (ok true)
  )
)

;; Cancel an unclaimed bounty and return funds to creator
;; @param bounty-id: The unique identifier of the bounty to cancel
;; @returns: Success status as boolean
(define-public (revoke-bounty (bounty-id uint))
  (let
    (
      (bounty-record (unwrap! (map-get? bounty-registry { bounty-identifier: bounty-id }) ERR-BOUNTY-NOT-FOUND))
    )
    ;; Validate bounty identifier is valid
    (asserts! (validate-bounty-exists bounty-id) ERR-INVALID-BOUNTY-IDENTIFIER)
    ;; Verify caller is the bounty creator
    (asserts! (is-eq tx-sender (get creator-address bounty-record)) ERR-UNAUTHORIZED-ACCESS)
    ;; Check bounty is still available
    (asserts! (get available-for-claiming bounty-record) ERR-BOUNTY-NOT-AVAILABLE)
    ;; Verify bounty hasn't been claimed
    (asserts! (is-none (get completed-by bounty-record)) ERR-BOUNTY-ALREADY-CLAIMED)
    
    ;; Return escrowed funds to creator
    (try! (as-contract (stx-transfer? (get reward-amount bounty-record) tx-sender (get creator-address bounty-record))))
    
    ;; Mark bounty as unavailable
    (map-set bounty-registry
      { bounty-identifier: bounty-id }
      (merge bounty-record {
        available-for-claiming: false
      })
    )
    
    (ok true)
  )
)

;; Dispute Resolution System
;; Initiate a dispute for a claimed bounty
;; @param bounty-id: The unique identifier of the bounty to dispute
;; @param dispute-reason: Reason for disputing the bounty completion
;; @returns: Success status as boolean
(define-public (initiate-dispute (bounty-id uint) (dispute-reason (string-utf8 256)))
  (let
    (
      (bounty-record (unwrap! (map-get? bounty-registry { bounty-identifier: bounty-id }) ERR-BOUNTY-NOT-FOUND))
    )
    ;; Validate bounty identifier is valid
    (asserts! (validate-bounty-exists bounty-id) ERR-INVALID-BOUNTY-IDENTIFIER)
    ;; Verify caller is the bounty creator
    (asserts! (is-eq tx-sender (get creator-address bounty-record)) ERR-UNAUTHORIZED-ACCESS)
    ;; Verify bounty has been claimed
    (asserts! (is-some (get completed-by bounty-record)) ERR-BOUNTY-NOT-CLAIMED)
    ;; Check no active dispute exists
    (asserts! (not (get has-active-dispute bounty-record)) ERR-DISPUTE-ALREADY-EXISTS)
    ;; Validate dispute reason is not empty
    (asserts! (validate-description-not-empty dispute-reason) ERR-EMPTY-DESCRIPTION)
    
    ;; Update bounty record with dispute information
    (map-set bounty-registry
      { bounty-identifier: bounty-id }
      (merge bounty-record {
        has-active-dispute: true,
        dispute-reason: (some dispute-reason)
      })
    )
    
    (ok true)
  )
)

;; Resolve a dispute (only contract owner can resolve)
;; @param bounty-id: The unique identifier of the disputed bounty
;; @param award-to-solver: If true, keeps payment with solver; if false, returns to creator
;; @returns: Success status as boolean
(define-public (resolve-dispute (bounty-id uint) (award-to-solver bool))
  (let
    (
      (bounty-record (unwrap! (map-get? bounty-registry { bounty-identifier: bounty-id }) ERR-BOUNTY-NOT-FOUND))
      (solver-address (unwrap! (get completed-by bounty-record) ERR-BOUNTY-NOT-CLAIMED))
    )
    ;; Verify caller is contract owner
    (asserts! (verify-contract-ownership) ERR-UNAUTHORIZED-ACCESS)
    ;; Validate bounty identifier is valid
    (asserts! (validate-bounty-exists bounty-id) ERR-INVALID-BOUNTY-IDENTIFIER)
    ;; Check dispute is active
    (asserts! (get has-active-dispute bounty-record) ERR-NO-ACTIVE-DISPUTE)
    
    ;; If awarding to creator, transfer funds back from solver
    (if (not award-to-solver)
      (begin
        (try! (stx-transfer? (get reward-amount bounty-record) solver-address (get creator-address bounty-record)))
        ;; Update statistics to reverse the completion
        (update-user-stats solver-address u0 u0 u0 (get reward-amount bounty-record))
      )
      true
    )
    
    ;; Close the dispute
    (map-set bounty-registry
      { bounty-identifier: bounty-id }
      (merge bounty-record {
        has-active-dispute: false
      })
    )
    
    (ok true)
  )
)

;; Extend Bounty Reward
;; Add additional funds to an existing bounty to increase the reward
;; @param bounty-id: The unique identifier of the bounty to extend
;; @param additional-amount: Additional STX amount to add to the bounty
;; @returns: Success status as boolean
(define-public (extend-bounty-reward (bounty-id uint) (additional-amount uint))
  (let
    (
      (bounty-record (unwrap! (map-get? bounty-registry { bounty-identifier: bounty-id }) ERR-BOUNTY-NOT-FOUND))
    )
    ;; Validate bounty identifier is valid
    (asserts! (validate-bounty-exists bounty-id) ERR-INVALID-BOUNTY-IDENTIFIER)
    ;; Verify caller is the bounty creator
    (asserts! (is-eq tx-sender (get creator-address bounty-record)) ERR-UNAUTHORIZED-ACCESS)
    ;; Check bounty is still available for claiming
    (asserts! (get available-for-claiming bounty-record) ERR-BOUNTY-NOT-AVAILABLE)
    ;; Verify bounty hasn't been claimed yet
    (asserts! (is-none (get completed-by bounty-record)) ERR-BOUNTY-ALREADY-CLAIMED)
    ;; Validate additional amount is positive
    (asserts! (> additional-amount u0) ERR-INVALID-EXTENSION-AMOUNT)
    ;; Verify creator has sufficient balance for extension
    (asserts! (>= (stx-get-balance tx-sender) additional-amount) ERR-INSUFFICIENT-FUNDS)
    
    ;; Transfer additional amount to contract escrow
    (try! (stx-transfer? additional-amount tx-sender (as-contract tx-sender)))
    
    ;; Update bounty record with new total reward
    (map-set bounty-registry
      { bounty-identifier: bounty-id }
      (merge bounty-record {
        reward-amount: (+ (get reward-amount bounty-record) additional-amount)
      })
    )
    
    ;; Update creator statistics
    (update-user-stats tx-sender u0 u0 u0 additional-amount)
    
    (ok true)
  )
)

;; Retrieve complete details for a specific bounty
;; @param bounty-id: The unique identifier of the bounty
;; @returns: Optional bounty record with all details
(define-read-only (fetch-bounty-details (bounty-id uint))
  (map-get? bounty-registry { bounty-identifier: bounty-id })
)

;; Get the total count of bounties created on the platform
;; @returns: Total number of bounties
(define-read-only (fetch-total-bounty-count)
  (var-get total-bounties-created)
)

;; Retrieve user statistics for a specific address
;; @param user-address: The principal address of the user
;; @returns: Optional user statistics record
(define-read-only (fetch-user-statistics (user-address principal))
  (map-get? user-statistics { user-address: user-address })
)

;; Retrieve a list of available bounties up to a specified limit
;; @param maximum-results: Maximum number of bounties to return
;; @returns: List of available bounty records
(define-read-only (fetch-available-bounties (maximum-results uint))
  (let
    (
      (current-bounty-count (var-get total-bounties-created))
      (results-limit (calculate-minimum maximum-results current-bounty-count))
    )
    (filter check-bounty-availability 
      (map fetch-bounty-details 
        (generate-sequence-list results-limit)
      )
    )
  )
)

;; Check if a bounty record is available for claiming
(define-private (check-bounty-availability (bounty-record (optional {
    creator-address: principal,
    task-description: (string-utf8 256),
    reward-amount: uint,
    available-for-claiming: bool,
    completed-by: (optional principal),
    timestamp-created: uint,
    timestamp-completed: (optional uint),
    has-active-dispute: bool,
    dispute-reason: (optional (string-utf8 256))
  })))
  (match bounty-record
    record-data (get available-for-claiming record-data)
    false
  )
)

;; Generate a sequence list for iteration up to specified limit
(define-private (generate-sequence-list (limit-value uint))
  (list
    u0 u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15
    u16 u17 u18 u19 u20 u21 u22 u23 u24 u25 u26 u27 u28 u29 u30 u31
  )
)

;; Calculate the minimum of two unsigned integers
(define-private (calculate-minimum (first-value uint) (second-value uint))
  (if (<= first-value second-value) first-value second-value)
)