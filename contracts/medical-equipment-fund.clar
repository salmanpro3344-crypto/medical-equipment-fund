;; Tokenized Community Medical Equipment Fund
;; A crowdfunding platform for medical equipment with milestone-based payouts

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-campaign-expired (err u105))
(define-constant err-campaign-active (err u106))
(define-constant err-campaign-not-funded (err u107))
(define-constant err-milestone-not-ready (err u108))
(define-constant err-already-claimed (err u109))
(define-constant err-invalid-percentage (err u110))
(define-constant err-invalid-amount (err u111))
(define-constant err-campaign-paused (err u112))
(define-constant err-not-contributor (err u113))
(define-constant err-voting-closed (err u114))
(define-constant err-already-voted (err u115))
(define-constant err-milestone-incomplete (err u116))
(define-constant err-refund-not-available (err u117))

;; Data Variables
(define-data-var campaign-nonce uint u0)
(define-data-var milestone-nonce uint u0)
(define-data-var verifier-nonce uint u0)

;; Campaign Status
(define-constant status-active u1)
(define-constant status-funded u2)
(define-constant status-completed u3)
(define-constant status-failed u4)
(define-constant status-paused u5)

;; Milestone Status
(define-constant milestone-pending u1)
(define-constant milestone-in-progress u2)
(define-constant milestone-completed u3)
(define-constant milestone-verified u4)
(define-constant milestone-disputed u5)

;; Data Maps

;; Campaign storage
(define-map campaigns
  { campaign-id: uint }
  {
    creator: principal,
    equipment-name: (string-ascii 100),
    description: (string-ascii 500),
    target-amount: uint,
    min-threshold: uint,
    current-amount: uint,
    deadline: uint,
    status: uint,
    total-milestones: uint,
    completed-milestones: uint,
    created-at: uint,
    paused: bool
  }
)

;; Milestone storage
(define-map milestones
  { milestone-id: uint }
  {
    campaign-id: uint,
    sequence: uint,
    description: (string-ascii 300),
    payout-percentage: uint,
    status: uint,
    verifier: (optional principal),
    verified-at: (optional uint),
    amount-released: uint
  }
)

;; Campaign to milestone mapping
(define-map campaign-milestones
  { campaign-id: uint, sequence: uint }
  { milestone-id: uint }
)

;; Contributor records
(define-map contributions
  { campaign-id: uint, contributor: principal }
  {
    amount: uint,
    tokens: uint,
    refunded: bool,
    contributed-at: uint
  }
)

;; Total contributions per campaign
(define-map campaign-contributors
  { campaign-id: uint }
  { count: uint, total-amount: uint }
)

;; Authorized verifiers
(define-map authorized-verifiers
  { verifier: principal }
  { authorized: bool, campaigns-verified: uint, added-at: uint }
)

;; Voting records for disputed milestones
(define-map milestone-votes
  { milestone-id: uint, voter: principal }
  { vote: bool, weight: uint, voted-at: uint }
)

;; Vote tallies
(define-map milestone-vote-tally
  { milestone-id: uint }
  { yes-votes: uint, no-votes: uint, total-voters: uint, voting-deadline: uint }
)

;; Withdrawal tracking
(define-map withdrawals
  { campaign-id: uint, milestone-id: uint }
  { amount: uint, withdrawn-at: uint, recipient: principal }
)

;; Read-only functions

(define-read-only (get-campaign (campaign-id uint))
  (map-get? campaigns { campaign-id: campaign-id })
)

(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones { milestone-id: milestone-id })
)

(define-read-only (get-campaign-milestone (campaign-id uint) (sequence uint))
  (match (map-get? campaign-milestones { campaign-id: campaign-id, sequence: sequence })
    milestone-data (map-get? milestones { milestone-id: (get milestone-id milestone-data) })
    none
  )
)

(define-read-only (get-contribution (campaign-id uint) (contributor principal))
  (map-get? contributions { campaign-id: campaign-id, contributor: contributor })
)

(define-read-only (is-verifier (verifier principal))
  (match (map-get? authorized-verifiers { verifier: verifier })
    verifier-data (get authorized verifier-data)
    false
  )
)

(define-read-only (get-campaign-stats (campaign-id uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    campaign-data
      (ok {
        target: (get target-amount campaign-data),
        current: (get current-amount campaign-data),
        percentage: (/ (* (get current-amount campaign-data) u100) (get target-amount campaign-data)),
        status: (get status campaign-data),
        milestones-total: (get total-milestones campaign-data),
        milestones-completed: (get completed-milestones campaign-data)
      })
    err-not-found
  )
)

(define-read-only (get-milestone-vote-status (milestone-id uint))
  (map-get? milestone-vote-tally { milestone-id: milestone-id })
)

(define-read-only (calculate-refund-amount (campaign-id uint) (contributor principal))
  (match (get-contribution campaign-id contributor)
    contribution-data
      (if (get refunded contribution-data)
        (ok u0)
        (ok (get amount contribution-data))
      )
    err-not-found
  )
)

;; Public functions

;; Create a new campaign
(define-public (create-campaign 
  (equipment-name (string-ascii 100))
  (description (string-ascii 500))
  (target-amount uint)
  (min-threshold uint)
  (deadline uint)
  (total-milestones uint)
)
  (let
    (
      (campaign-id (+ (var-get campaign-nonce) u1))
    )
    (asserts! (> target-amount u0) err-invalid-amount)
    (asserts! (>= target-amount min-threshold) err-invalid-amount)
    (asserts! (> deadline stacks-block-height) err-campaign-expired)
    (asserts! (> total-milestones u0) err-invalid-amount)
    
    (map-set campaigns
      { campaign-id: campaign-id }
      {
        creator: tx-sender,
        equipment-name: equipment-name,
        description: description,
        target-amount: target-amount,
        min-threshold: min-threshold,
        current-amount: u0,
        deadline: deadline,
        status: status-active,
        total-milestones: total-milestones,
        completed-milestones: u0,
        created-at: stacks-block-height,
        paused: false
      }
    )
    
    (var-set campaign-nonce campaign-id)
    (ok campaign-id)
  )
)

;; Add milestone to campaign
(define-public (add-milestone
  (campaign-id uint)
  (sequence uint)
  (description (string-ascii 300))
  (payout-percentage uint)
)
  (let
    (
      (milestone-id (+ (var-get milestone-nonce) u1))
      (campaign (unwrap! (get-campaign campaign-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator campaign)) err-unauthorized)
    (asserts! (<= payout-percentage u100) err-invalid-percentage)
    (asserts! (<= sequence (get total-milestones campaign)) err-invalid-amount)
    
    (map-set milestones
      { milestone-id: milestone-id }
      {
        campaign-id: campaign-id,
        sequence: sequence,
        description: description,
        payout-percentage: payout-percentage,
        status: milestone-pending,
        verifier: none,
        verified-at: none,
        amount-released: u0
      }
    )
    
    (map-set campaign-milestones
      { campaign-id: campaign-id, sequence: sequence }
      { milestone-id: milestone-id }
    )
    
    (var-set milestone-nonce milestone-id)
    (ok milestone-id)
  )
)

;; Contribute to campaign
(define-public (contribute (campaign-id uint) (amount uint))
  (let
    (
      (campaign (unwrap! (get-campaign campaign-id) err-not-found))
      (existing-contribution (get-contribution campaign-id tx-sender))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (is-eq (get status campaign) status-active) err-campaign-expired)
    (asserts! (<= stacks-block-height (get deadline campaign)) err-campaign-expired)
    (asserts! (not (get paused campaign)) err-campaign-paused)
    
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (match existing-contribution
      prev-contribution
        (map-set contributions
          { campaign-id: campaign-id, contributor: tx-sender }
          {
            amount: (+ (get amount prev-contribution) amount),
            tokens: (+ (get tokens prev-contribution) amount),
            refunded: false,
            contributed-at: (get contributed-at prev-contribution)
          }
        )
      (map-set contributions
        { campaign-id: campaign-id, contributor: tx-sender }
        {
          amount: amount,
          tokens: amount,
          refunded: false,
          contributed-at: stacks-block-height
        }
      )
    )
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { current-amount: (+ (get current-amount campaign) amount) })
    )
    
    (ok true)
  )
)

;; Finalize campaign funding
(define-public (finalize-campaign (campaign-id uint))
  (let
    (
      (campaign (unwrap! (get-campaign campaign-id) err-not-found))
    )
    (asserts! (is-eq (get status campaign) status-active) err-campaign-active)
    (asserts! (>= stacks-block-height (get deadline campaign)) err-campaign-active)
    
    (if (>= (get current-amount campaign) (get min-threshold campaign))
      (begin
        (map-set campaigns
          { campaign-id: campaign-id }
          (merge campaign { status: status-funded })
        )
        (ok true)
      )
      (begin
        (map-set campaigns
          { campaign-id: campaign-id }
          (merge campaign { status: status-failed })
        )
        (ok false)
      )
    )
  )
)

;; Add authorized verifier
(define-public (add-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-verifiers
      { verifier: verifier }
      {
        authorized: true,
        campaigns-verified: u0,
        added-at: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Verify milestone completion
(define-public (verify-milestone (milestone-id uint))
  (let
    (
      (milestone (unwrap! (get-milestone milestone-id) err-not-found))
      (campaign (unwrap! (get-campaign (get campaign-id milestone)) err-not-found))
    )
    (asserts! (is-verifier tx-sender) err-unauthorized)
    (asserts! (is-eq (get status milestone) milestone-in-progress) err-milestone-not-ready)
    
    (map-set milestones
      { milestone-id: milestone-id }
      (merge milestone {
        status: milestone-verified,
        verifier: (some tx-sender),
        verified-at: (some stacks-block-height)
      })
    )
    
    (ok true)
  )
)

;; Request milestone payout
(define-public (request-payout (campaign-id uint) (milestone-id uint))
  (let
    (
      (campaign (unwrap! (get-campaign campaign-id) err-not-found))
      (milestone (unwrap! (get-milestone milestone-id) err-not-found))
      (payout-amount (/ (* (get target-amount campaign) (get payout-percentage milestone)) u100))
    )
    (asserts! (is-eq tx-sender (get creator campaign)) err-unauthorized)
    (asserts! (is-eq (get campaign-id milestone) campaign-id) err-not-found)
    (asserts! (is-eq (get status milestone) milestone-verified) err-milestone-incomplete)
    (asserts! (is-eq (get status campaign) status-funded) err-campaign-not-funded)
    
    (try! (as-contract (stx-transfer? payout-amount tx-sender (get creator campaign))))
    
    (map-set milestones
      { milestone-id: milestone-id }
      (merge milestone { amount-released: payout-amount })
    )
    
    (map-set withdrawals
      { campaign-id: campaign-id, milestone-id: milestone-id }
      {
        amount: payout-amount,
        withdrawn-at: stacks-block-height,
        recipient: (get creator campaign)
      }
    )
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign {
        completed-milestones: (+ (get completed-milestones campaign) u1)
      })
    )
    
    (if (is-eq (+ (get completed-milestones campaign) u1) (get total-milestones campaign))
      (map-set campaigns
        { campaign-id: campaign-id }
        (merge campaign { status: status-completed })
      )
      true
    )
    
    (ok payout-amount)
  )
)

;; Mark milestone as in progress
(define-public (start-milestone (milestone-id uint))
  (let
    (
      (milestone (unwrap! (get-milestone milestone-id) err-not-found))
      (campaign (unwrap! (get-campaign (get campaign-id milestone)) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator campaign)) err-unauthorized)
    (asserts! (is-eq (get status milestone) milestone-pending) err-milestone-not-ready)
    
    (map-set milestones
      { milestone-id: milestone-id }
      (merge milestone { status: milestone-in-progress })
    )
    (ok true)
  )
)

;; Claim refund for failed campaign
(define-public (claim-refund (campaign-id uint))
  (let
    (
      (campaign (unwrap! (get-campaign campaign-id) err-not-found))
      (contribution (unwrap! (get-contribution campaign-id tx-sender) err-not-contributor))
    )
    (asserts! (is-eq (get status campaign) status-failed) err-refund-not-available)
    (asserts! (not (get refunded contribution)) err-already-claimed)
    (asserts! (> (get amount contribution) u0) err-invalid-amount)
    
    (try! (as-contract (stx-transfer? (get amount contribution) tx-sender tx-sender)))
    
    (map-set contributions
      { campaign-id: campaign-id, contributor: tx-sender }
      (merge contribution { refunded: true })
    )
    
    (ok (get amount contribution))
  )
)

;; Emergency pause campaign
(define-public (pause-campaign (campaign-id uint))
  (let
    (
      (campaign (unwrap! (get-campaign campaign-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { paused: true, status: status-paused })
    )
    (ok true)
  )
)

;; Resume paused campaign
(define-public (resume-campaign (campaign-id uint))
  (let
    (
      (campaign (unwrap! (get-campaign campaign-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get paused campaign) err-campaign-active)
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { paused: false, status: status-active })
    )
    (ok true)
  )
)

;; Vote on disputed milestone
(define-public (vote-on-milestone (milestone-id uint) (approve bool))
  (let
    (
      (milestone (unwrap! (get-milestone milestone-id) err-not-found))
      (contribution (unwrap! (get-contribution (get campaign-id milestone) tx-sender) err-not-contributor))
      (vote-weight (get tokens contribution))
    )
    (asserts! (is-eq (get status milestone) milestone-disputed) err-voting-closed)
    (asserts! (is-none (map-get? milestone-votes { milestone-id: milestone-id, voter: tx-sender })) err-already-voted)
    
    (map-set milestone-votes
      { milestone-id: milestone-id, voter: tx-sender }
      {
        vote: approve,
        weight: vote-weight,
        voted-at: stacks-block-height
      }
    )
    
    (match (map-get? milestone-vote-tally { milestone-id: milestone-id })
      existing-tally
        (map-set milestone-vote-tally
          { milestone-id: milestone-id }
          {
            yes-votes: (if approve (+ (get yes-votes existing-tally) vote-weight) (get yes-votes existing-tally)),
            no-votes: (if approve (get no-votes existing-tally) (+ (get no-votes existing-tally) vote-weight)),
            total-voters: (+ (get total-voters existing-tally) u1),
            voting-deadline: (get voting-deadline existing-tally)
          }
        )
      (map-set milestone-vote-tally
        { milestone-id: milestone-id }
        {
          yes-votes: (if approve vote-weight u0),
          no-votes: (if approve u0 vote-weight),
          total-voters: u1,
          voting-deadline: (+ stacks-block-height u144)
        }
      )
    )
    
    (ok true)
  )
)

;; title: medical-equipment-fund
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

