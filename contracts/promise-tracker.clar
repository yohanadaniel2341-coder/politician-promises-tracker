;; Politician Promises Tracker Contract
;; A transparent accountability system for tracking political campaign commitments

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-not-authorized (err u100))
(define-constant err-promise-not-found (err u101))
(define-constant err-milestone-not-found (err u102))
(define-constant err-already-voted (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-deadline-passed (err u105))
(define-constant err-invalid-category (err u106))
(define-constant err-promise-exists (err u107))
(define-constant err-milestone-exists (err u108))
(define-constant err-insufficient-votes (err u109))

;; Status constants
(define-constant status-pending u0)
(define-constant status-in-progress u1)
(define-constant status-completed u2)
(define-constant status-failed u3)
(define-constant status-cancelled u4)

;; Category constants
(define-constant category-healthcare u1)
(define-constant category-education u2)
(define-constant category-infrastructure u3)
(define-constant category-economy u4)
(define-constant category-environment u5)
(define-constant category-security u6)
(define-constant category-justice u7)
(define-constant category-other u8)

;; Configuration
(define-data-var verification-threshold uint u10)
(define-data-var promise-counter uint u0)
(define-data-var milestone-counter uint u0)

;; Data Maps
(define-map promises
  uint
  {
    politician: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    category: uint,
    status: uint,
    deadline: uint,
    created-at: uint,
    total-milestones: uint,
    completed-milestones: uint
  }
)

(define-map milestones
  { promise-id: uint, milestone-id: uint }
  {
    description: (string-ascii 300),
    deadline: uint,
    status: uint,
    evidence: (string-ascii 200),
    verification-votes: uint,
    created-at: uint
  }
)

(define-map verifications
  { promise-id: uint, milestone-id: uint, verifier: principal }
  {
    vote: bool,
    timestamp: uint
  }
)

(define-map politician-stats
  principal
  {
    total-promises: uint,
    completed-promises: uint,
    failed-promises: uint,
    on-time-completions: uint,
    total-milestones: uint,
    reputation-score: uint
  }
)

;; Promise Management Functions

(define-public (register-promise (title (string-ascii 100)) (description (string-ascii 500)) (category uint) (deadline uint))
  (let
    (
      (promise-id (+ (var-get promise-counter) u1))
      (politician tx-sender)
      (current-block stacks-block-height)
    )
    (asserts! (and (>= category category-healthcare) (<= category category-other)) err-invalid-category)
    (asserts! (> deadline current-block) err-deadline-passed)
    
    (map-set promises promise-id
      {
        politician: politician,
        title: title,
        description: description,
        category: category,
        status: status-pending,
        deadline: deadline,
        created-at: current-block,
        total-milestones: u0,
        completed-milestones: u0
      }
    )
    
    (var-set promise-counter promise-id)
    (update-politician-stats politician u1 u0 u0 u0 u0)
    (ok promise-id)
  )
)

(define-public (add-milestone (promise-id uint) (description (string-ascii 300)) (deadline uint))
  (let
    (
      (promise (unwrap! (map-get? promises promise-id) err-promise-not-found))
      (milestone-id (+ (var-get milestone-counter) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get politician promise)) err-not-authorized)
    (asserts! (> deadline current-block) err-deadline-passed)
    (asserts! (<= deadline (get deadline promise)) err-deadline-passed)
    
    (map-set milestones { promise-id: promise-id, milestone-id: milestone-id }
      {
        description: description,
        deadline: deadline,
        status: status-pending,
        evidence: "",
        verification-votes: u0,
        created-at: current-block
      }
    )
    
    (map-set promises promise-id
      (merge promise { total-milestones: (+ (get total-milestones promise) u1) })
    )
    
    (var-set milestone-counter milestone-id)
    (ok milestone-id)
  )
)

(define-public (submit-milestone-evidence (promise-id uint) (milestone-id uint) (evidence (string-ascii 200)))
  (let
    (
      (promise (unwrap! (map-get? promises promise-id) err-promise-not-found))
      (milestone (unwrap! (map-get? milestones { promise-id: promise-id, milestone-id: milestone-id }) err-milestone-not-found))
    )
    (asserts! (is-eq tx-sender (get politician promise)) err-not-authorized)
    (asserts! (is-eq (get status milestone) status-pending) err-invalid-status)
    
    (map-set milestones { promise-id: promise-id, milestone-id: milestone-id }
      (merge milestone { evidence: evidence, status: status-in-progress })
    )
    (ok true)
  )
)

(define-public (verify-milestone (promise-id uint) (milestone-id uint) (approval bool))
  (let
    (
      (milestone (unwrap! (map-get? milestones { promise-id: promise-id, milestone-id: milestone-id }) err-milestone-not-found))
      (existing-vote (map-get? verifications { promise-id: promise-id, milestone-id: milestone-id, verifier: tx-sender }))
      (current-block stacks-block-height)
    )
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (is-eq (get status milestone) status-in-progress) err-invalid-status)
    
    (map-set verifications
      { promise-id: promise-id, milestone-id: milestone-id, verifier: tx-sender }
      { vote: approval, timestamp: current-block }
    )
    
    (if approval
      (let
        (
          (new-votes (+ (get verification-votes milestone) u1))
        )
        (map-set milestones { promise-id: promise-id, milestone-id: milestone-id }
          (merge milestone { verification-votes: new-votes })
        )
        
        (if (>= new-votes (var-get verification-threshold))
          (begin
            (try! (complete-milestone promise-id milestone-id))
            (ok true)
          )
          (ok true)
        )
      )
      (ok true)
    )
  )
)

(define-private (complete-milestone (promise-id uint) (milestone-id uint))
  (let
    (
      (promise (unwrap! (map-get? promises promise-id) err-promise-not-found))
      (milestone (unwrap! (map-get? milestones { promise-id: promise-id, milestone-id: milestone-id }) err-milestone-not-found))
      (new-completed (+ (get completed-milestones promise) u1))
      (current-block stacks-block-height)
      (on-time (if (<= current-block (get deadline milestone)) u1 u0))
    )
    (map-set milestones { promise-id: promise-id, milestone-id: milestone-id }
      (merge milestone { status: status-completed })
    )
    
    (map-set promises promise-id
      (merge promise { completed-milestones: new-completed })
    )
    
    (if (is-eq new-completed (get total-milestones promise))
      (begin
        (map-set promises promise-id
          (merge promise { status: status-completed })
        )
        (update-politician-stats (get politician promise) u0 u1 u0 on-time u0)
        (ok true)
      )
      (ok true)
    )
  )
)

(define-public (update-promise-status (promise-id uint) (new-status uint))
  (let
    (
      (promise (unwrap! (map-get? promises promise-id) err-promise-not-found))
    )
    (asserts! (is-eq tx-sender (get politician promise)) err-not-authorized)
    (asserts! (and (>= new-status status-pending) (<= new-status status-cancelled)) err-invalid-status)
    
    (map-set promises promise-id
      (merge promise { status: new-status })
    )
    
    (if (is-eq new-status status-failed)
      (begin
        (update-politician-stats (get politician promise) u0 u0 u1 u0 u0)
        (ok true)
      )
      (ok true)
    )
  )
)

;; Statistics and Analytics Functions

(define-private (update-politician-stats (politician principal) (new-promises uint) (completed uint) (failed uint) (on-time uint) (milestone-count uint))
  (let
    (
      (current-stats (default-to
        { total-promises: u0, completed-promises: u0, failed-promises: u0, on-time-completions: u0, total-milestones: u0, reputation-score: u0 }
        (map-get? politician-stats politician)
      ))
    )
    (let
      (
        (updated-stats
          {
            total-promises: (+ (get total-promises current-stats) new-promises),
            completed-promises: (+ (get completed-promises current-stats) completed),
            failed-promises: (+ (get failed-promises current-stats) failed),
            on-time-completions: (+ (get on-time-completions current-stats) on-time),
            total-milestones: (+ (get total-milestones current-stats) milestone-count),
            reputation-score: (calculate-reputation-score
              (+ (get total-promises current-stats) new-promises)
              (+ (get completed-promises current-stats) completed)
              (+ (get on-time-completions current-stats) on-time)
            )
          }
        )
      )
      (map-set politician-stats politician updated-stats)
      true
    )
  )
)

(define-private (calculate-reputation-score (total uint) (completed uint) (on-time uint))
  (if (is-eq total u0)
    u0
    (let
      (
        (completion-rate (/ (* completed u100) total))
        (on-time-rate (if (is-eq completed u0) u0 (/ (* on-time u100) completed)))
      )
      (/ (+ (* completion-rate u7) (* on-time-rate u3)) u10)
    )
  )
)

;; Read-only Functions

(define-read-only (get-promise (promise-id uint))
  (ok (map-get? promises promise-id))
)

(define-read-only (get-milestone (promise-id uint) (milestone-id uint))
  (ok (map-get? milestones { promise-id: promise-id, milestone-id: milestone-id }))
)

(define-read-only (get-politician-stats (politician principal))
  (ok (map-get? politician-stats politician))
)

(define-read-only (get-verification (promise-id uint) (milestone-id uint) (verifier principal))
  (ok (map-get? verifications { promise-id: promise-id, milestone-id: milestone-id, verifier: verifier }))
)

(define-read-only (get-promise-progress (promise-id uint))
  (let
    (
      (promise (unwrap! (map-get? promises promise-id) err-promise-not-found))
    )
    (ok {
      total: (get total-milestones promise),
      completed: (get completed-milestones promise),
      percentage: (if (is-eq (get total-milestones promise) u0)
        u0
        (/ (* (get completed-milestones promise) u100) (get total-milestones promise))
      )
    })
  )
)

(define-read-only (get-verification-threshold)
  (ok (var-get verification-threshold))
)

(define-read-only (get-promise-counter)
  (ok (var-get promise-counter))
)

(define-read-only (get-milestone-counter)
  (ok (var-get milestone-counter))
)

;; Administrative Functions

(define-public (set-verification-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-not-authorized)
    (var-set verification-threshold new-threshold)
    (ok true)
  )
)

;; title: promise-tracker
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

