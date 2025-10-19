;; Solivagant Dark Pool Exchange
;; A privacy-preserving decentralized exchange using commitment schemes and time-locked reveals
;; Enables large trades without market impact through encrypted order matching

;; ===================================
;; Constants & Error Codes
;; ===================================

(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u1000))
(define-constant ERR_INVALID_COMMITMENT (err u1001))
(define-constant ERR_ORDER_EXPIRED (err u1002))
(define-constant ERR_ORDER_NOT_FOUND (err u1003))
(define-constant ERR_REVEAL_TOO_EARLY (err u1004))
(define-constant ERR_REVEAL_TOO_LATE (err u1005))
(define-constant ERR_INVALID_REVEAL (err u1006))
(define-constant ERR_INSUFFICIENT_COLLATERAL (err u1007))
(define-constant ERR_ORDER_ALREADY_MATCHED (err u1008))
(define-constant ERR_PRICE_MISMATCH (err u1009))
(define-constant ERR_ALREADY_SETTLED (err u1010))
(define-constant ERR_NOT_MATCHED (err u1011))
(define-constant ERR_INVALID_AMOUNT (err u1012))
(define-constant ERR_PAUSED (err u1013))
(define-constant ERR_INVALID_TOKEN (err u1014))
(define-constant ERR_TRANSFER_FAILED (err u1015))
(define-constant ERR_SLIPPAGE_EXCEEDED (err u1016))

;; Time constants (in blocks)
(define-constant COMMITMENT_PERIOD u144) ;; ~24 hours at 10min/block
(define-constant REVEAL_PERIOD u72)      ;; ~12 hours
(define-constant SETTLEMENT_PERIOD u36)  ;; ~6 hours

;; Fee constants (basis points)
(define-constant MAKER_FEE_BPS u10)  ;; 0.10%
(define-constant TAKER_FEE_BPS u15)  ;; 0.15%
(define-constant BPS_DENOMINATOR u10000)

;; Collateral requirements (percentage)
(define-constant MIN_COLLATERAL_PCT u110) ;; 110% of order value

;; ===================================
;; Data Variables
;; ===================================

(define-data-var contract-paused bool false)
(define-data-var protocol-fee-recipient principal CONTRACT_OWNER)
(define-data-var total-volume-traded uint u0)
(define-data-var total-fees-collected uint u0)
(define-data-var order-nonce uint u0)
(define-data-var match-nonce uint u0)

;; ===================================
;; Data Maps
;; ===================================

;; Order commitment structure
(define-map order-commitments
  { order-id: uint }
  {
    maker: principal,
    commitment-hash: (buff 32),
    collateral-amount: uint,
    collateral-token: principal,
    created-at: uint,
    expires-at: uint,
    revealed: bool,
    matched: bool,
    settled: bool
  }
)

;; Revealed order details (only after reveal period)
(define-map revealed-orders
  { order-id: uint }
  {
    side: (string-ascii 4),        ;; "buy" or "sell"
    token-in: principal,
    token-out: principal,
    amount-in: uint,
    amount-out: uint,
    limit-price: uint,             ;; Price in 1e8 precision
    max-slippage-bps: uint,
    revealed-at: uint
  }
)

;; Order matching records
(define-map order-matches
  { match-id: uint }
  {
    maker-order: uint,
    taker-order: uint,
    matched-at: uint,
    settlement-deadline: uint,
    settled: bool,
    maker-settled: bool,
    taker-settled: bool
  }
)

;; User collateral balances per token
(define-map user-collateral
  { user: principal, token: principal }
  { amount: uint }
)

;; Whitelisted trading tokens
(define-map whitelisted-tokens
  { token: principal }
  { enabled: bool, min-trade-size: uint }
)

;; User trading statistics
(define-map user-stats
  { user: principal }
  {
    total-orders: uint,
    successful-trades: uint,
    volume-traded: uint,
    reputation-score: uint
  }
)

;; ===================================
;; Private Helper Functions
;; ===================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (calculate-fee (amount uint) (fee-bps uint))
  (/ (* amount fee-bps) BPS_DENOMINATOR)
)

(define-private (get-block-height)
  stacks-block-height
)

(define-private (validate-token (token principal))
  (default-to false 
    (get enabled (map-get? whitelisted-tokens { token: token }))
  )
)

(define-private (update-user-stats (user principal) (volume uint) (success bool))
  (let (
    (current-stats (default-to 
      { total-orders: u0, successful-trades: u0, volume-traded: u0, reputation-score: u0 }
      (map-get? user-stats { user: user })
    ))
  )
    (map-set user-stats
      { user: user }
      {
        total-orders: (+ (get total-orders current-stats) u1),
        successful-trades: (if success 
          (+ (get successful-trades current-stats) u1)
          (get successful-trades current-stats)
        ),
        volume-traded: (+ (get volume-traded current-stats) volume),
        reputation-score: (if success
          (+ (get reputation-score current-stats) u10)
          (get reputation-score current-stats)
        )
      }
    )
    (ok true)
  )
)

;; ===================================
;; Collateral Management
;; ===================================

(define-public (deposit-collateral (token principal) (amount uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (validate-token token) ERR_INVALID_TOKEN)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    (let (
      (current-balance (default-to u0 
        (get amount (map-get? user-collateral { user: tx-sender, token: token }))
      ))
    )
      ;; Transfer tokens from user to contract
      ;; In production, use actual SIP-010 token transfer
      ;; (try! (contract-call? token transfer amount tx-sender (as-contract tx-sender) none))
      
      (map-set user-collateral
        { user: tx-sender, token: token }
        { amount: (+ current-balance amount) }
      )
      (ok amount)
    )
  )
)

(define-public (withdraw-collateral (token principal) (amount uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    
    (let (
      (current-balance (default-to u0 
        (get amount (map-get? user-collateral { user: tx-sender, token: token }))
      ))
    )
      (asserts! (>= current-balance amount) ERR_INSUFFICIENT_COLLATERAL)
      
      (map-set user-collateral
        { user: tx-sender, token: token }
        { amount: (- current-balance amount) }
      )
      
      ;; Transfer tokens back to user
      ;; (try! (as-contract (contract-call? token transfer amount tx-sender tx-sender none)))
      
      (ok amount)
    )
  )
)

(define-read-only (get-collateral-balance (user principal) (token principal))
  (ok (default-to u0 
    (get amount (map-get? user-collateral { user: user, token: token }))
  ))
)

;; ===================================
;; Order Commitment Phase
;; ===================================

(define-public (commit-order 
  (commitment-hash (buff 32))
  (collateral-amount uint)
  (collateral-token principal)
)
  (let (
    (order-id (+ (var-get order-nonce) u1))
    (current-collateral (default-to u0 
      (get amount (map-get? user-collateral { user: tx-sender, token: collateral-token }))
    ))
    (expires-at (+ (get-block-height) COMMITMENT_PERIOD))
  )
    (if (and 
          (not (var-get contract-paused))
          (validate-token collateral-token)
          (> collateral-amount u0)
          (>= current-collateral collateral-amount))
      (let (
        (lock-result (map-set user-collateral
          { user: tx-sender, token: collateral-token }
          { amount: (- current-collateral collateral-amount) }
        ))
        (commit-result (map-set order-commitments
          { order-id: order-id }
          {
            maker: tx-sender,
            commitment-hash: commitment-hash,
            collateral-amount: collateral-amount,
            collateral-token: collateral-token,
            created-at: (get-block-height),
            expires-at: expires-at,
            revealed: false,
            matched: false,
            settled: false
          }
        ))
        (nonce-update (var-set order-nonce order-id))
        (stats-update (update-user-stats tx-sender u0 false))
      )
        (ok order-id)
      )
      (if (var-get contract-paused)
        ERR_PAUSED
        (if (not (validate-token collateral-token))
          ERR_INVALID_TOKEN
          (if (not (> collateral-amount u0))
            ERR_INVALID_AMOUNT
            ERR_INSUFFICIENT_COLLATERAL
          )
        )
      )
    )
  )
)

;; ===================================
;; Order Reveal Phase
;; ===================================

(define-public (reveal-order
  (order-id uint)
  (side (string-ascii 4))
  (token-in principal)
  (token-out principal)
  (amount-in uint)
  (amount-out uint)
  (limit-price uint)
  (max-slippage-bps uint)
  (salt (buff 32))
)
  (let (
    (order (unwrap! (map-get? order-commitments { order-id: order-id }) ERR_ORDER_NOT_FOUND))
    (reveal-hash (sha256 (concat 
      (concat (concat salt (unwrap-panic (to-consensus-buff? side))) 
              (concat (unwrap-panic (to-consensus-buff? token-in)) (unwrap-panic (to-consensus-buff? token-out))))
      (concat (concat (unwrap-panic (to-consensus-buff? amount-in)) (unwrap-panic (to-consensus-buff? amount-out)))
              (concat (unwrap-panic (to-consensus-buff? limit-price)) (unwrap-panic (to-consensus-buff? max-slippage-bps))))
    )))
    (current-block (get-block-height))
  )
    (asserts! (is-eq (get maker order) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (get revealed order)) ERR_INVALID_REVEAL)
    (asserts! (not (get matched order)) ERR_ORDER_ALREADY_MATCHED)
    (asserts! (>= current-block (get created-at order)) ERR_REVEAL_TOO_EARLY)
    (asserts! (< current-block (get expires-at order)) ERR_REVEAL_TOO_LATE)
    (asserts! (is-eq reveal-hash (get commitment-hash order)) ERR_INVALID_REVEAL)
    (asserts! (validate-token token-in) ERR_INVALID_TOKEN)
    (asserts! (validate-token token-out) ERR_INVALID_TOKEN)
    (asserts! (> amount-in u0) ERR_INVALID_AMOUNT)
    (asserts! (> amount-out u0) ERR_INVALID_AMOUNT)
    
    ;; Mark as revealed
    (map-set order-commitments
      { order-id: order-id }
      (merge order { revealed: true })
    )
    
    ;; Store revealed details
    (map-set revealed-orders
      { order-id: order-id }
      {
        side: side,
        token-in: token-in,
        token-out: token-out,
        amount-in: amount-in,
        amount-out: amount-out,
        limit-price: limit-price,
        max-slippage-bps: max-slippage-bps,
        revealed-at: current-block
      }
    )
    
    (ok true)
  )
)

;; ===================================
;; Order Matching
;; ===================================

(define-public (match-orders (maker-order-id uint) (taker-order-id uint))
  (let (
    (maker-commitment (unwrap! (map-get? order-commitments { order-id: maker-order-id }) ERR_ORDER_NOT_FOUND))
    (taker-commitment (unwrap! (map-get? order-commitments { order-id: taker-order-id }) ERR_ORDER_NOT_FOUND))
    (maker-order (unwrap! (map-get? revealed-orders { order-id: maker-order-id }) ERR_ORDER_NOT_FOUND))
    (taker-order (unwrap! (map-get? revealed-orders { order-id: taker-order-id }) ERR_ORDER_NOT_FOUND))
    (match-id (+ (var-get match-nonce) u1))
    (current-block (get-block-height))
    (maker-price (get limit-price maker-order))
    (taker-price (get limit-price taker-order))
  )
    (asserts! (not (var-get contract-paused)) ERR_PAUSED)
    (asserts! (get revealed maker-commitment) ERR_INVALID_REVEAL)
    (asserts! (get revealed taker-commitment) ERR_INVALID_REVEAL)
    (asserts! (not (get matched maker-commitment)) ERR_ORDER_ALREADY_MATCHED)
    (asserts! (not (get matched taker-commitment)) ERR_ORDER_ALREADY_MATCHED)
    
    ;; Validate orders are complementary
    (asserts! (is-eq (get token-in maker-order) (get token-out taker-order)) ERR_PRICE_MISMATCH)
    (asserts! (is-eq (get token-out maker-order) (get token-in taker-order)) ERR_PRICE_MISMATCH)
    
    ;; Check price compatibility (maker wants to buy at X, taker wants to sell at Y, where X >= Y)
    (asserts! (or
      (and (is-eq (get side maker-order) "buy") 
           (is-eq (get side taker-order) "sell")
           (>= maker-price taker-price))
      (and (is-eq (get side maker-order) "sell")
           (is-eq (get side taker-order) "buy")
           (<= maker-price taker-price))
    ) ERR_PRICE_MISMATCH)
    
    ;; Mark orders as matched
    (map-set order-commitments
      { order-id: maker-order-id }
      (merge maker-commitment { matched: true })
    )
    (map-set order-commitments
      { order-id: taker-order-id }
      (merge taker-commitment { matched: true })
    )
    
    ;; Create match record
    (map-set order-matches
      { match-id: match-id }
      {
        maker-order: maker-order-id,
        taker-order: taker-order-id,
        matched-at: current-block,
        settlement-deadline: (+ current-block SETTLEMENT_PERIOD),
        settled: false,
        maker-settled: false,
        taker-settled: false
      }
    )
    
    (var-set match-nonce match-id)
    (ok match-id)
  )
)

;; ===================================
;; Settlement
;; ===================================

(define-public (settle-trade (match-id uint))
  (let (
    (match-record (unwrap! (map-get? order-matches { match-id: match-id }) ERR_NOT_MATCHED))
    (maker-order-id (get maker-order match-record))
    (taker-order-id (get taker-order match-record))
    (maker-commitment (unwrap! (map-get? order-commitments { order-id: maker-order-id }) ERR_ORDER_NOT_FOUND))
    (taker-commitment (unwrap! (map-get? order-commitments { order-id: taker-order-id }) ERR_ORDER_NOT_FOUND))
    (maker-order (unwrap! (map-get? revealed-orders { order-id: maker-order-id }) ERR_ORDER_NOT_FOUND))
    (taker-order (unwrap! (map-get? revealed-orders { order-id: taker-order-id }) ERR_ORDER_NOT_FOUND))
    (current-block (get-block-height))
    (is-maker (is-eq tx-sender (get maker maker-commitment)))
    (is-taker (is-eq tx-sender (get maker taker-commitment)))
    (maker-fee (calculate-fee (get amount-in maker-order) MAKER_FEE_BPS))
    (taker-fee (calculate-fee (get amount-in taker-order) TAKER_FEE_BPS))
  )
    (asserts! (or is-maker is-taker) ERR_UNAUTHORIZED)
    (asserts! (not (get settled match-record)) ERR_ALREADY_SETTLED)
    (asserts! (< current-block (get settlement-deadline match-record)) ERR_ORDER_EXPIRED)
    
    ;; Execute the trade based on who's settling
    (if is-maker
      (begin
        ;; Maker settlement
        (asserts! (not (get maker-settled match-record)) ERR_ALREADY_SETTLED)
        
        ;; Transfer maker's tokens (minus fee)
        ;; In production: actual token transfers
        
        ;; Return collateral to maker
        (let (
          (maker-collateral-balance (default-to u0 
            (get amount (map-get? user-collateral { 
              user: (get maker maker-commitment), 
              token: (get collateral-token maker-commitment) 
            }))
          ))
        )
          (map-set user-collateral
            { user: (get maker maker-commitment), token: (get collateral-token maker-commitment) }
            { amount: (+ maker-collateral-balance (get collateral-amount maker-commitment)) }
          )
        )
        
        (map-set order-matches
          { match-id: match-id }
          (merge match-record { maker-settled: true })
        )
      )
      (begin
        ;; Taker settlement
        (asserts! (not (get taker-settled match-record)) ERR_ALREADY_SETTLED)
        
        ;; Transfer taker's tokens (minus fee)
        
        ;; Return collateral to taker
        (let (
          (taker-collateral-balance (default-to u0 
            (get amount (map-get? user-collateral { 
              user: (get maker taker-commitment), 
              token: (get collateral-token taker-commitment) 
            }))
          ))
        )
          (map-set user-collateral
            { user: (get maker taker-commitment), token: (get collateral-token taker-commitment) }
            { amount: (+ taker-collateral-balance (get collateral-amount taker-commitment)) }
          )
        )
        
        (map-set order-matches
          { match-id: match-id }
          (merge match-record { taker-settled: true })
        )
      )
    )
    
    ;; Check if both parties have settled
    (let (
      (updated-match (unwrap! (map-get? order-matches { match-id: match-id }) ERR_NOT_MATCHED))
    )
      (if (and (get maker-settled updated-match) (get taker-settled updated-match))
        (begin
          ;; Mark as fully settled
          (let (
            (trade-volume (get amount-in maker-order))
            (commit-update-1 (map-set order-commitments
              { order-id: maker-order-id }
              (merge maker-commitment { settled: true })
            ))
            (commit-update-2 (map-set order-commitments
              { order-id: taker-order-id }
              (merge taker-commitment { settled: true })
            ))
            (match-update (map-set order-matches
              { match-id: match-id }
              (merge updated-match { settled: true })
            ))
            (stats-1 (update-user-stats (get maker maker-commitment) trade-volume true))
            (stats-2 (update-user-stats (get maker taker-commitment) trade-volume true))
            (volume-update (var-set total-volume-traded (+ (var-get total-volume-traded) trade-volume)))
            (fee-update (var-set total-fees-collected (+ (var-get total-fees-collected) (+ maker-fee taker-fee))))
          )
            (ok { settled: true, volume: trade-volume })
          )
        )
        (ok { settled: false, volume: u0 })
      )
    )
  )
)

;; ===================================
;; Order Cancellation
;; ===================================

(define-public (cancel-order (order-id uint))
  (let (
    (order (unwrap! (map-get? order-commitments { order-id: order-id }) ERR_ORDER_NOT_FOUND))
    (current-block (get-block-height))
  )
    (asserts! (is-eq (get maker order) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (get matched order)) ERR_ORDER_ALREADY_MATCHED)
    (asserts! (or
      (>= current-block (get expires-at order))
      (not (get revealed order))
    ) ERR_INVALID_REVEAL)
    
    ;; Return collateral
    (let (
      (current-collateral (default-to u0 
        (get amount (map-get? user-collateral { 
          user: tx-sender, 
          token: (get collateral-token order) 
        }))
      ))
    )
      (map-set user-collateral
        { user: tx-sender, token: (get collateral-token order) }
        { amount: (+ current-collateral (get collateral-amount order)) }
      )
    )
    
    ;; Remove order
    (map-delete order-commitments { order-id: order-id })
    (map-delete revealed-orders { order-id: order-id })
    
    (ok true)
  )
)

;; ===================================
;; Admin Functions
;; ===================================

(define-public (add-whitelisted-token (token principal) (min-trade-size uint))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (map-set whitelisted-tokens
      { token: token }
      { enabled: true, min-trade-size: min-trade-size }
    )
    (ok true)
  )
)

(define-public (remove-whitelisted-token (token principal))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (map-set whitelisted-tokens
      { token: token }
      { enabled: false, min-trade-size: u0 }
    )
    (ok true)
  )
)

(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (var-set contract-paused paused)
    (ok true)
  )
)

(define-public (set-fee-recipient (recipient principal))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (var-set protocol-fee-recipient recipient)
    (ok true)
  )
)

;; ===================================
;; Read-Only Functions
;; ===================================

(define-read-only (get-order-commitment (order-id uint))
  (ok (map-get? order-commitments { order-id: order-id }))
)

(define-read-only (get-revealed-order (order-id uint))
  (ok (map-get? revealed-orders { order-id: order-id }))
)

(define-read-only (get-match (match-id uint))
  (ok (map-get? order-matches { match-id: match-id }))
)

(define-read-only (get-user-stats (user principal))
  (ok (map-get? user-stats { user: user }))
)

(define-read-only (get-protocol-stats)
  (ok {
    total-volume: (var-get total-volume-traded),
    total-fees: (var-get total-fees-collected),
    total-orders: (var-get order-nonce),
    total-matches: (var-get match-nonce),
    paused: (var-get contract-paused)
  })
)

(define-read-only (is-token-whitelisted (token principal))
  (ok (validate-token token))
)