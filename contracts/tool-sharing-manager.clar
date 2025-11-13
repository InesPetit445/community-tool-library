;; Tool Sharing Manager Smart Contract
;; Manages community tool inventory, lending/borrowing, maintenance, and workshops

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-tool-unavailable (err u105))
(define-constant err-already-borrowed (err u106))
(define-constant err-overdue (err u107))

;; Data Variables
(define-data-var total-tools uint u0)
(define-data-var total-members uint u0)
(define-data-var total-borrows uint u0)
(define-data-var total-workshops uint u0)

;; Data Maps
(define-map tools
  uint
  {
    owner: principal,
    name: (string-ascii 100),
    category: (string-ascii 50),
    description: (string-ascii 300),
    condition: (string-ascii 20),
    available: bool,
    total-borrows: uint,
    registration-block: uint
  }
)

(define-map members
  principal
  {
    reputation-score: uint,
    total-borrows: uint,
    total-lends: uint,
    verified: bool,
    active: bool
  }
)

(define-map borrow-records
  uint
  {
    tool-id: uint,
    borrower: principal,
    lender: principal,
    borrow-date: uint,
    due-date: uint,
    return-date: uint,
    returned: bool,
    condition-rating: uint
  }
)

(define-map maintenance-records
  { tool-id: uint, maintenance-id: uint }
  {
    performed-by: principal,
    maintenance-type: (string-ascii 50),
    date: uint,
    notes: (string-ascii 200),
    cost: uint
  }
)

(define-map workshops
  uint
  {
    organizer: principal,
    title: (string-ascii 100),
    tool-focus: (string-ascii 100),
    workshop-date: uint,
    max-participants: uint,
    participant-count: uint,
    status: (string-ascii 20)
  }
)

(define-map workshop-participants
  { workshop-id: uint, participant: principal }
  { registered: bool, attended: bool }
)

;; Private Functions
(define-private (is-overdue (due-date uint))
  (> stacks-block-height due-date)
)

;; Public Functions - Member Management
(define-public (register-member)
  (let
    (
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? members caller)) err-already-exists)
    (map-set members
      caller
      {
        reputation-score: u50,
        total-borrows: u0,
        total-lends: u0,
        verified: false,
        active: true
      }
    )
    (var-set total-members (+ (var-get total-members) u1))
    (ok true)
  )
)

(define-public (verify-member (member principal))
  (let
    (
      (member-data (unwrap! (map-get? members member) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set members
      member
      (merge member-data { verified: true })
    )
    (ok true)
  )
)

;; Public Functions - Tool Management
(define-public (register-tool (name (string-ascii 100)) (category (string-ascii 50)) (description (string-ascii 300)))
  (let
    (
      (caller tx-sender)
      (tool-id (+ (var-get total-tools) u1))
      (member-data (unwrap! (map-get? members caller) err-not-found))
    )
    (asserts! (get verified member-data) err-unauthorized)
    (asserts! (> (len name) u0) err-invalid-input)
    (map-set tools
      tool-id
      {
        owner: caller,
        name: name,
        category: category,
        description: description,
        condition: "good",
        available: true,
        total-borrows: u0,
        registration-block: stacks-block-height
      }
    )
    (var-set total-tools tool-id)
    (ok tool-id)
  )
)

(define-public (update-tool-condition (tool-id uint) (new-condition (string-ascii 20)))
  (let
    (
      (caller tx-sender)
      (tool-data (unwrap! (map-get? tools tool-id) err-not-found))
    )
    (asserts! (is-eq caller (get owner tool-data)) err-unauthorized)
    (map-set tools
      tool-id
      (merge tool-data { condition: new-condition })
    )
    (ok true)
  )
)

(define-public (toggle-tool-availability (tool-id uint))
  (let
    (
      (caller tx-sender)
      (tool-data (unwrap! (map-get? tools tool-id) err-not-found))
    )
    (asserts! (is-eq caller (get owner tool-data)) err-unauthorized)
    (map-set tools
      tool-id
      (merge tool-data { available: (not (get available tool-data)) })
    )
    (ok true)
  )
)

;; Public Functions - Borrowing
(define-public (borrow-tool (tool-id uint) (due-date uint))
  (let
    (
      (caller tx-sender)
      (borrow-id (+ (var-get total-borrows) u1))
      (tool-data (unwrap! (map-get? tools tool-id) err-not-found))
      (borrower-data (unwrap! (map-get? members caller) err-not-found))
      (lender-data (unwrap! (map-get? members (get owner tool-data)) err-not-found))
    )
    (asserts! (get available tool-data) err-tool-unavailable)
    (asserts! (get verified borrower-data) err-unauthorized)
    (asserts! (> due-date stacks-block-height) err-invalid-input)
    (map-set borrow-records
      borrow-id
      {
        tool-id: tool-id,
        borrower: caller,
        lender: (get owner tool-data),
        borrow-date: stacks-block-height,
        due-date: due-date,
        return-date: u0,
        returned: false,
        condition-rating: u0
      }
    )
    (map-set tools
      tool-id
      (merge tool-data {
        available: false,
        total-borrows: (+ (get total-borrows tool-data) u1)
      })
    )
    (map-set members
      caller
      (merge borrower-data { total-borrows: (+ (get total-borrows borrower-data) u1) })
    )
    (map-set members
      (get owner tool-data)
      (merge lender-data { total-lends: (+ (get total-lends lender-data) u1) })
    )
    (var-set total-borrows borrow-id)
    (ok borrow-id)
  )
)

(define-public (return-tool (borrow-id uint) (condition-rating uint))
  (let
    (
      (caller tx-sender)
      (borrow-data (unwrap! (map-get? borrow-records borrow-id) err-not-found))
      (tool-data (unwrap! (map-get? tools (get tool-id borrow-data)) err-not-found))
    )
    (asserts! (is-eq caller (get borrower borrow-data)) err-unauthorized)
    (asserts! (not (get returned borrow-data)) err-already-borrowed)
    (asserts! (<= condition-rating u5) err-invalid-input)
    (map-set borrow-records
      borrow-id
      (merge borrow-data {
        returned: true,
        return-date: stacks-block-height,
        condition-rating: condition-rating
      })
    )
    (map-set tools
      (get tool-id borrow-data)
      (merge tool-data { available: true })
    )
    (ok true)
  )
)

;; Public Functions - Maintenance
(define-public (record-maintenance (tool-id uint) (maintenance-id uint) (maintenance-type (string-ascii 50)) (notes (string-ascii 200)) (cost uint))
  (let
    (
      (caller tx-sender)
      (tool-data (unwrap! (map-get? tools tool-id) err-not-found))
    )
    (asserts! (is-eq caller (get owner tool-data)) err-unauthorized)
    (map-set maintenance-records
      { tool-id: tool-id, maintenance-id: maintenance-id }
      {
        performed-by: caller,
        maintenance-type: maintenance-type,
        date: stacks-block-height,
        notes: notes,
        cost: cost
      }
    )
    (ok true)
  )
)

;; Public Functions - Workshops
(define-public (create-workshop (title (string-ascii 100)) (tool-focus (string-ascii 100)) (workshop-date uint) (max-participants uint))
  (let
    (
      (caller tx-sender)
      (workshop-id (+ (var-get total-workshops) u1))
      (member-data (unwrap! (map-get? members caller) err-not-found))
    )
    (asserts! (get verified member-data) err-unauthorized)
    (map-set workshops
      workshop-id
      {
        organizer: caller,
        title: title,
        tool-focus: tool-focus,
        workshop-date: workshop-date,
        max-participants: max-participants,
        participant-count: u0,
        status: "scheduled"
      }
    )
    (var-set total-workshops workshop-id)
    (ok workshop-id)
  )
)

(define-public (register-for-workshop (workshop-id uint))
  (let
    (
      (caller tx-sender)
      (workshop-data (unwrap! (map-get? workshops workshop-id) err-not-found))
    )
    (asserts! (< (get participant-count workshop-data) (get max-participants workshop-data)) err-tool-unavailable)
    (map-set workshop-participants
      { workshop-id: workshop-id, participant: caller }
      { registered: true, attended: false }
    )
    (map-set workshops
      workshop-id
      (merge workshop-data { participant-count: (+ (get participant-count workshop-data) u1) })
    )
    (ok true)
  )
)

(define-public (mark-workshop-attendance (workshop-id uint) (participant principal))
  (let
    (
      (caller tx-sender)
      (workshop-data (unwrap! (map-get? workshops workshop-id) err-not-found))
      (participant-data (unwrap! (map-get? workshop-participants { workshop-id: workshop-id, participant: participant }) err-not-found))
    )
    (asserts! (is-eq caller (get organizer workshop-data)) err-unauthorized)
    (map-set workshop-participants
      { workshop-id: workshop-id, participant: participant }
      (merge participant-data { attended: true })
    )
    (ok true)
  )
)

;; Read-Only Functions
(define-read-only (get-tool (tool-id uint))
  (map-get? tools tool-id)
)

(define-read-only (get-member (member principal))
  (map-get? members member)
)

(define-read-only (get-borrow-record (borrow-id uint))
  (map-get? borrow-records borrow-id)
)

(define-read-only (get-maintenance-record (tool-id uint) (maintenance-id uint))
  (map-get? maintenance-records { tool-id: tool-id, maintenance-id: maintenance-id })
)

(define-read-only (get-workshop (workshop-id uint))
  (map-get? workshops workshop-id)
)

(define-read-only (get-workshop-participant (workshop-id uint) (participant principal))
  (map-get? workshop-participants { workshop-id: workshop-id, participant: participant })
)

(define-read-only (get-platform-stats)
  (ok {
    total-tools: (var-get total-tools),
    total-members: (var-get total-members),
    total-borrows: (var-get total-borrows),
    total-workshops: (var-get total-workshops)
  })
)

;; title: tool-sharing-manager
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

