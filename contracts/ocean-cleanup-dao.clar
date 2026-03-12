;; Ocean Cleanup DAO - Decentralized funding and verification for ocean cleanup missions
;; A comprehensive DAO system for funding verified ocean cleanup initiatives

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u100))
(define-constant err-invalid-mission (err u101))
(define-constant err-mission-not-found (err u102))
(define-constant err-already-voted (err u103))
(define-constant err-voting-ended (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-mission-not-approved (err u106))
(define-constant err-already-member (err u107))
(define-constant err-not-member (err u108))
(define-constant err-invalid-amount (err u109))
(define-constant err-mission-already-funded (err u110))
(define-constant err-mission-not-completed (err u111))
(define-constant err-already-verified (err u112))
(define-constant err-verification-failed (err u113))

;; Mission status constants
(define-constant status-proposed u0)
(define-constant status-voting u1)
(define-constant status-approved u2)
(define-constant status-funded u3)
(define-constant status-in-progress u4)
(define-constant status-completed u5)
(define-constant status-verified u6)
(define-constant status-rejected u7)

;; Voting periods and thresholds
(define-constant voting-period u144) ;; ~24 hours in blocks
(define-constant approval-threshold u60) ;; 60% approval needed
(define-constant min-governance-tokens u1000000) ;; 1 STX worth of tokens

;; Data Variables
(define-data-var next-mission-id uint u1)
(define-data-var next-member-id uint u1)
(define-data-var total-treasury uint u0)
(define-data-var total-governance-tokens uint u0)
(define-data-var mission-count uint u0)
(define-data-var verified-missions uint u0)

;; Data Maps

;; Member management
(define-map members
  { member-id: uint }
  {
    address: principal,
    governance-tokens: uint,
    reputation-score: uint,
    missions-completed: uint,
    join-block: uint,
    is-verifier: bool
  }
)

(define-map member-lookup principal uint)

;; Mission data structure
(define-map missions
  { mission-id: uint }
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    location: (string-ascii 100),
    target-amount: uint,
    current-funding: uint,
    cleanup-area-sqkm: uint,
    estimated-waste-kg: uint,
    status: uint,
    votes-for: uint,
    votes-against: uint,
    total-voters: uint,
    voting-end-block: uint,
    created-block: uint,
    completion-data: (optional (string-ascii 200)),
    verification-count: uint,
    verified: bool,
    rewards-distributed: bool
  }
)

;; Vote tracking
(define-map mission-votes
  { mission-id: uint, voter: principal }
  {
    vote: bool, ;; true for yes, false for no
    voting-power: uint,
    block-height: uint
  }
)

;; Funding contributions
(define-map mission-contributions
  { mission-id: uint, contributor: principal }
  {
    amount: uint,
    block-height: uint
  }
)

;; Mission verification data
(define-map mission-verifications
  { mission-id: uint, verifier: principal }
  {
    verified: bool,
    waste-collected-kg: uint,
    area-cleaned-sqkm: uint,
    verification-notes: (string-ascii 200),
    verification-block: uint
  }
)

;; Governance token balance tracking
(define-map governance-balances principal uint)

;; Public Functions

;; Member Registration
(define-public (register-member)
  (let
    (
      (member-id (var-get next-member-id))
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? member-lookup caller)) err-already-member)
    
    ;; Create member record
    (map-set members
      { member-id: member-id }
      {
        address: caller,
        governance-tokens: u0,
        reputation-score: u100, ;; Starting reputation
        missions-completed: u0,
        join-block: stacks-block-height,
        is-verifier: false
      }
    )
    
    ;; Set lookup mapping
    (map-set member-lookup caller member-id)
    
    ;; Update member counter
    (var-set next-member-id (+ member-id u1))
    
    (ok member-id)
  )
)

;; Purchase governance tokens
(define-public (purchase-governance-tokens (amount uint))
  (let
    (
      (caller tx-sender)
      (current-balance (default-to u0 (map-get? governance-balances caller)))
    )
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? amount caller (as-contract tx-sender)))
    
    ;; Update governance token balance
    (map-set governance-balances caller (+ current-balance amount))
    
    ;; Update total tokens
    (var-set total-governance-tokens (+ (var-get total-governance-tokens) amount))
    
    ;; Update member governance tokens if registered
    (match (map-get? member-lookup caller)
      member-id
      (match (map-get? members { member-id: member-id })
        member-data
        (map-set members
          { member-id: member-id }
          (merge member-data { governance-tokens: (+ (get governance-tokens member-data) amount) })
        )
        false
      )
      false
    )
    
    (ok amount)
  )
)

;; Submit mission proposal
(define-public (submit-mission
    (title (string-ascii 100))
    (description (string-ascii 500))
    (location (string-ascii 100))
    (target-amount uint)
    (cleanup-area-sqkm uint)
    (estimated-waste-kg uint)
  )
  (let
    (
      (mission-id (var-get next-mission-id))
      (caller tx-sender)
      (current-block stacks-block-height)
    )
    ;; Validate inputs
    (asserts! (> target-amount u0) err-invalid-amount)
    (asserts! (> cleanup-area-sqkm u0) err-invalid-mission)
    (asserts! (> estimated-waste-kg u0) err-invalid-mission)
    
    ;; Ensure caller is a member
    (asserts! (is-some (map-get? member-lookup caller)) err-not-member)
    
    ;; Create mission record
    (map-set missions
      { mission-id: mission-id }
      {
        proposer: caller,
        title: title,
        description: description,
        location: location,
        target-amount: target-amount,
        current-funding: u0,
        cleanup-area-sqkm: cleanup-area-sqkm,
        estimated-waste-kg: estimated-waste-kg,
        status: status-voting,
        votes-for: u0,
        votes-against: u0,
        total-voters: u0,
        voting-end-block: (+ current-block voting-period),
        created-block: current-block,
        completion-data: none,
        verification-count: u0,
        verified: false,
        rewards-distributed: false
      }
    )
    
    ;; Update counters
    (var-set next-mission-id (+ mission-id u1))
    (var-set mission-count (+ (var-get mission-count) u1))
    
    (ok mission-id)
  )
)

;; Vote on mission proposal
(define-public (vote-on-mission (mission-id uint) (vote bool))
  (let
    (
      (caller tx-sender)
      (voting-power (default-to u0 (map-get? governance-balances caller)))
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-mission-not-found))
    )
    ;; Validate voting conditions
    (asserts! (>= voting-power min-governance-tokens) err-not-authorized)
    (asserts! (is-eq (get status mission) status-voting) err-voting-ended)
    (asserts! (< stacks-block-height (get voting-end-block mission)) err-voting-ended)
    (asserts! (is-none (map-get? mission-votes { mission-id: mission-id, voter: caller })) err-already-voted)
    
    ;; Record vote
    (map-set mission-votes
      { mission-id: mission-id, voter: caller }
      {
        vote: vote,
        voting-power: voting-power,
        block-height: stacks-block-height
      }
    )
    
    ;; Update mission vote counts
    (map-set missions
      { mission-id: mission-id }
      (merge mission
        {
          votes-for: (if vote (+ (get votes-for mission) voting-power) (get votes-for mission)),
          votes-against: (if vote (get votes-against mission) (+ (get votes-against mission) voting-power)),
          total-voters: (+ (get total-voters mission) u1)
        }
      )
    )
    
    (ok true)
  )
)

;; Finalize mission voting
(define-public (finalize-mission-voting (mission-id uint))
  (let
    (
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-mission-not-found))
      (total-votes (+ (get votes-for mission) (get votes-against mission)))
      (approval-percentage (if (> total-votes u0) (* (/ (get votes-for mission) total-votes) u100) u0))
    )
    ;; Check if voting period has ended
    (asserts! (>= stacks-block-height (get voting-end-block mission)) err-voting-ended)
    (asserts! (is-eq (get status mission) status-voting) err-voting-ended)
    
    ;; Update mission status based on voting result
    (if (>= approval-percentage approval-threshold)
      (map-set missions
        { mission-id: mission-id }
        (merge mission { status: status-approved })
      )
      (map-set missions
        { mission-id: mission-id }
        (merge mission { status: status-rejected })
      )
    )
    
    (ok (>= approval-percentage approval-threshold))
  )
)

;; Fund approved mission
(define-public (fund-mission (mission-id uint) (amount uint))
  (let
    (
      (caller tx-sender)
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-mission-not-found))
      (current-contribution (default-to u0 (get amount (map-get? mission-contributions { mission-id: mission-id, contributor: caller }))))
    )
    ;; Validate mission status and amount
    (asserts! (is-eq (get status mission) status-approved) err-mission-not-approved)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Transfer funds to contract
    (try! (stx-transfer? amount caller (as-contract tx-sender)))
    
    ;; Record contribution
    (map-set mission-contributions
      { mission-id: mission-id, contributor: caller }
      {
        amount: (+ current-contribution amount),
        block-height: stacks-block-height
      }
    )
    
    ;; Update mission funding
    (let
      (
        (new-funding (+ (get current-funding mission) amount))
      )
      (map-set missions
        { mission-id: mission-id }
        (merge mission
          {
            current-funding: new-funding,
            status: (if (>= new-funding (get target-amount mission)) status-funded status-approved)
          }
        )
      )
    )
    
    ;; Update treasury
    (var-set total-treasury (+ (var-get total-treasury) amount))
    
    (ok amount)
  )
)

;; Start mission execution (for mission proposer)
(define-public (start-mission (mission-id uint))
  (let
    (
      (caller tx-sender)
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-mission-not-found))
    )
    ;; Only mission proposer can start
    (asserts! (is-eq caller (get proposer mission)) err-not-authorized)
    (asserts! (is-eq (get status mission) status-funded) err-mission-not-approved)
    
    ;; Update status to in-progress
    (map-set missions
      { mission-id: mission-id }
      (merge mission { status: status-in-progress })
    )
    
    (ok true)
  )
)

;; Submit mission completion data
(define-public (submit-completion-data (mission-id uint) (completion-data (string-ascii 200)))
  (let
    (
      (caller tx-sender)
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-mission-not-found))
    )
    ;; Only mission proposer can submit completion
    (asserts! (is-eq caller (get proposer mission)) err-not-authorized)
    (asserts! (is-eq (get status mission) status-in-progress) err-mission-not-approved)
    
    ;; Update mission with completion data
    (map-set missions
      { mission-id: mission-id }
      (merge mission
        {
          status: status-completed,
          completion-data: (some completion-data)
        }
      )
    )
    
    (ok true)
  )
)

;; Verify mission completion (for verifiers)
(define-public (verify-mission
    (mission-id uint)
    (verified bool)
    (waste-collected-kg uint)
    (area-cleaned-sqkm uint)
    (verification-notes (string-ascii 200))
  )
  (let
    (
      (caller tx-sender)
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-mission-not-found))
      (member-id (unwrap! (map-get? member-lookup caller) err-not-member))
      (member-data (unwrap! (map-get? members { member-id: member-id }) err-not-member))
    )
    ;; Only verifiers can verify
    (asserts! (get is-verifier member-data) err-not-authorized)
    (asserts! (is-eq (get status mission) status-completed) err-mission-not-completed)
    (asserts! (is-none (map-get? mission-verifications { mission-id: mission-id, verifier: caller })) err-already-verified)
    
    ;; Record verification
    (map-set mission-verifications
      { mission-id: mission-id, verifier: caller }
      {
        verified: verified,
        waste-collected-kg: waste-collected-kg,
        area-cleaned-sqkm: area-cleaned-sqkm,
        verification-notes: verification-notes,
        verification-block: stacks-block-height
      }
    )
    
    ;; Update mission verification count
    (let
      (
        (new-verification-count (+ (get verification-count mission) u1))
      )
      (map-set missions
        { mission-id: mission-id }
        (merge mission
          {
            verification-count: new-verification-count,
            verified: (and verified (>= new-verification-count u2)), ;; Require 2+ verifications
            status: (if (and verified (>= new-verification-count u2)) status-verified (get status mission))
          }
        )
      )
      
      ;; If verified, update verified missions count
      (if (and verified (>= new-verification-count u2))
        (var-set verified-missions (+ (var-get verified-missions) u1))
        false
      )
    )
    
    (ok true)
  )
)

;; Distribute rewards for verified missions
(define-public (distribute-mission-rewards (mission-id uint))
  (let
    (
      (mission (unwrap! (map-get? missions { mission-id: mission-id }) err-mission-not-found))
      (reward-amount (/ (get target-amount mission) u10)) ;; 10% bonus reward
    )
    ;; Check if mission is verified and rewards not yet distributed
    (asserts! (get verified mission) err-verification-failed)
    (asserts! (not (get rewards-distributed mission)) err-already-verified)
    
    ;; Transfer reward to mission proposer
    (try! (as-contract (stx-transfer? reward-amount tx-sender (get proposer mission))))
    
    ;; Update mission rewards status
    (map-set missions
      { mission-id: mission-id }
      (merge mission { rewards-distributed: true })
    )
    
    ;; Update proposer's mission completed count and reputation
    (match (map-get? member-lookup (get proposer mission))
      member-id
      (match (map-get? members { member-id: member-id })
        member-data
        (map-set members
          { member-id: member-id }
          (merge member-data
            {
              missions-completed: (+ (get missions-completed member-data) u1),
              reputation-score: (+ (get reputation-score member-data) u50)
            }
          )
        )
        false
      )
      false
    )
    
    (ok reward-amount)
  )
)

;; Apply to become a verifier
(define-public (apply-as-verifier)
  (let
    (
      (caller tx-sender)
      (member-id (unwrap! (map-get? member-lookup caller) err-not-member))
      (member-data (unwrap! (map-get? members { member-id: member-id }) err-not-member))
      (governance-tokens (default-to u0 (map-get? governance-balances caller)))
    )
    ;; Require minimum governance tokens and reputation
    (asserts! (>= governance-tokens (* min-governance-tokens u5)) err-not-authorized) ;; 5x minimum
    (asserts! (>= (get reputation-score member-data) u200) err-not-authorized)
    
    ;; Update member to verifier status
    (map-set members
      { member-id: member-id }
      (merge member-data { is-verifier: true })
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get mission details
(define-read-only (get-mission (mission-id uint))
  (map-get? missions { mission-id: mission-id })
)

;; Get member details
(define-read-only (get-member (member-id uint))
  (map-get? members { member-id: member-id })
)

;; Get member by address
(define-read-only (get-member-by-address (address principal))
  (match (map-get? member-lookup address)
    member-id (map-get? members { member-id: member-id })
    none
  )
)

;; Get governance token balance
(define-read-only (get-governance-balance (address principal))
  (default-to u0 (map-get? governance-balances address))
)

;; Get mission vote
(define-read-only (get-mission-vote (mission-id uint) (voter principal))
  (map-get? mission-votes { mission-id: mission-id, voter: voter })
)

;; Get mission contribution
(define-read-only (get-mission-contribution (mission-id uint) (contributor principal))
  (map-get? mission-contributions { mission-id: mission-id, contributor: contributor })
)

;; Get mission verification
(define-read-only (get-mission-verification (mission-id uint) (verifier principal))
  (map-get? mission-verifications { mission-id: mission-id, verifier: verifier })
)

;; Get DAO statistics
(define-read-only (get-dao-stats)
  {
    total-treasury: (var-get total-treasury),
    total-governance-tokens: (var-get total-governance-tokens),
    mission-count: (var-get mission-count),
    verified-missions: (var-get verified-missions),
    next-mission-id: (var-get next-mission-id),
    next-member-id: (var-get next-member-id)
  }
)

;; Check if address is member
(define-read-only (is-member (address principal))
  (is-some (map-get? member-lookup address))
)

;; Check if member is verifier
(define-read-only (is-verifier (address principal))
  (match (get-member-by-address address)
    member-data (get is-verifier member-data)
    false
  )
)

;; Get mission funding progress
(define-read-only (get-funding-progress (mission-id uint))
  (match (map-get? missions { mission-id: mission-id })
    mission
    (some
      {
        current-funding: (get current-funding mission),
        target-amount: (get target-amount mission),
        percentage: (if (> (get target-amount mission) u0)
                      (* (/ (get current-funding mission) (get target-amount mission)) u100)
                      u0
                    )
      }
    )
    none
  )
)

;; Private functions

;; Calculate voting power based on governance tokens and reputation
(define-private (calculate-voting-power (address principal))
  (let
    (
      (governance-tokens (default-to u0 (map-get? governance-balances address)))
      (member-data (get-member-by-address address))
    )
    (match member-data
      member
      (* governance-tokens (/ (get reputation-score member) u100))
      governance-tokens
    )
  )
)

