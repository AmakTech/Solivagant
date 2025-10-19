# Solivagant Dark Pool Exchange

A privacy-preserving decentralized exchange (DEX) built on the Stacks blockchain that enables large-scale trading without market impact through cryptographic commitment schemes and time-locked order reveals.

## Overview

Solivagant implements a dark pool trading system where orders remain hidden until strategic reveal periods, protecting traders from front-running, MEV attacks, and market manipulation. The protocol uses a three-phase trading mechanism with collateralized commitments to ensure trust-minimized execution.

## Key Features

### Privacy Protection
- **Cryptographic Commitments**: Orders submitted as SHA-256 hashes hide trading intentions
- **Time-Locked Reveals**: 24-hour commitment period prevents information leakage
- **Zero Knowledge Trading**: Counterparties discover match details only after commitment
- **MEV Resistance**: Commitment scheme eliminates sandwich attacks and front-running

### Three-Phase Trading System

#### Phase 1: Commitment (24 hours)
Traders submit cryptographic hashes of their orders along with collateral:
- Hash contains: order side, tokens, amounts, price limits, slippage tolerance
- Requires 110% collateralization to prevent spam and ensure execution
- Orders expire if not revealed within the commitment window

#### Phase 2: Reveal (12 hours)
After commitment period, traders reveal order details using their salt:
- Contract validates hash matches original commitment
- Order details become visible for matching
- Collateral remains locked until settlement or cancellation

#### Phase 3: Settlement (6 hours)
Matched orders execute through atomic swaps:
- Dual-sided settlement requires both parties to confirm
- Automatic collateral return upon successful settlement
- Fee collection: 0.10% maker fee, 0.15% taker fee

### Security Architecture

**Collateral Management**
- Per-token collateral tracking prevents cross-contamination
- Over-collateralization (110%) protects against defaults
- Granular balance management with deposit/withdrawal controls

**Access Control**
- Order-specific authorization checks
- Time-based operation windows
- Emergency pause functionality for admin intervention

**Token Whitelisting**
- Curated token list prevents malicious assets
- Minimum trade size requirements per token
- Dynamic enable/disable controls

### Advanced Features

**Reputation System**
- Tracks successful trade completion rates
- Rewards reliable traders with higher reputation scores
- Enables future fee tier optimization

**Protocol Analytics**
- Total volume traded across all pairs
- Aggregate fee collection metrics
- Per-user trading statistics
- Order and match counters

**Gas Optimization**
- Commitment hashes minimize on-chain storage
- Lazy evaluation of settlements
- Efficient composite key structures in maps
- No loops or unbounded iterations

## Smart Contract Architecture

### Core Components

**Data Structures**
```clarity
order-commitments       → Stores hashed orders with collateral
revealed-orders         → Contains decrypted order details after reveal
order-matches          → Links compatible buy/sell orders
user-collateral        → Tracks per-user, per-token balances
whitelisted-tokens     → Approved trading assets
user-stats             → Reputation and trading metrics
```

**State Variables**
- `contract-paused`: Emergency circuit breaker
- `protocol-fee-recipient`: Revenue destination
- `total-volume-traded`: Aggregate trading volume
- `total-fees-collected`: Protocol earnings
- `order-nonce`: Unique order identifier counter
- `match-nonce`: Unique match identifier counter

### Key Functions

#### User Operations

**`commit-order`**
Submit a cryptographic commitment for a new order.
```clarity
(commit-order 
  (commitment-hash (buff 32))
  (collateral-amount uint)
  (collateral-token principal))
→ (response uint uint)
```

**`reveal-order`**
Decrypt and publish order details after commitment period.
```clarity
(reveal-order
  (order-id uint)
  (side (string-ascii 4))
  (token-in principal)
  (token-out principal)
  (amount-in uint)
  (amount-out uint)
  (limit-price uint)
  (max-slippage-bps uint)
  (salt (buff 32)))
→ (response bool uint)
```

**`match-orders`**
Link compatible buy and sell orders for settlement.
```clarity
(match-orders 
  (maker-order-id uint) 
  (taker-order-id uint))
→ (response uint uint)
```

**`settle-trade`**
Execute matched order and transfer assets.
```clarity
(settle-trade (match-id uint))
→ (response {settled: bool, volume: uint} uint)
```

**`cancel-order`**
Cancel unrevealed or expired orders and reclaim collateral.
```clarity
(cancel-order (order-id uint))
→ (response bool uint)
```

#### Collateral Management

**`deposit-collateral`**
Add tokens to your collateral balance for future orders.
```clarity
(deposit-collateral (token principal) (amount uint))
→ (response uint uint)
```

**`withdraw-collateral`**
Remove unused collateral from the contract.
```clarity
(withdraw-collateral (token principal) (amount uint))
→ (response uint uint)
```

#### Read-Only Queries

**`get-order-commitment`**
Retrieve commitment details for an order.
```clarity
(get-order-commitment (order-id uint))
→ (response (optional commitment-data) uint)
```

**`get-revealed-order`**
Access decrypted order information.
```clarity
(get-revealed-order (order-id uint))
→ (response (optional order-data) uint)
```

**`get-match`**
View matching and settlement status.
```clarity
(get-match (match-id uint))
→ (response (optional match-data) uint)
```

**`get-collateral-balance`**
Check your available collateral for a token.
```clarity
(get-collateral-balance (user principal) (token principal))
→ (response uint uint)
```

**`get-user-stats`**
View trading history and reputation.
```clarity
(get-user-stats (user principal))
→ (response (optional stats-data) uint)
```

**`get-protocol-stats`**
Access global protocol metrics.
```clarity
(get-protocol-stats)
→ (response protocol-data uint)
```

### Administrative Functions

**`add-whitelisted-token`**
Enable a new token for trading.
```clarity
(add-whitelisted-token (token principal) (min-trade-size uint))
→ (response bool uint)
```

**`remove-whitelisted-token`**
Disable a token from trading.
```clarity
(remove-whitelisted-token (token principal))
→ (response bool uint)
```

**`set-contract-paused`**
Emergency pause all trading operations.
```clarity
(set-contract-paused (paused bool))
→ (response bool uint)
```

**`set-fee-recipient`**
Update protocol fee destination address.
```clarity
(set-fee-recipient (recipient principal))
→ (response bool uint)
```

## Trading Workflow

### Example: Large BTC/STX Trade

**Step 1: Prepare Commitment**
```javascript
// Off-chain: Create commitment hash
const orderDetails = {
  side: "buy",
  tokenIn: "STX_CONTRACT_ADDRESS",
  tokenOut: "BTC_CONTRACT_ADDRESS",
  amountIn: 1000000, // 1M STX
  amountOut: 50000,  // 0.5 BTC
  limitPrice: 20000000, // Price in 1e8 precision
  maxSlippageBps: 100, // 1% max slippage
  salt: randomBytes(32)
};

const commitmentHash = sha256(
  salt + side + tokenIn + tokenOut + 
  amountIn + amountOut + limitPrice + maxSlippageBps
);
```

**Step 2: Submit Commitment**
```clarity
(contract-call? .solivagant commit-order
  commitmentHash
  u1100000  ;; 110% collateral = 1.1M STX
  .stx-token)
;; Returns: (ok u1) - order-id
```

**Step 3: Wait for Commitment Period**
Wait 144 blocks (~24 hours) for commitment window to pass.

**Step 4: Reveal Order**
```clarity
(contract-call? .solivagant reveal-order
  u1                    ;; order-id
  "buy"                 ;; side
  .stx-token           ;; token-in
  .btc-token           ;; token-out
  u1000000             ;; amount-in
  u50000               ;; amount-out
  u20000000            ;; limit-price
  u100                 ;; max-slippage-bps
  salt)                ;; original salt
;; Returns: (ok true)
```

**Step 5: Order Matching**
Another trader or automated matcher links compatible orders:
```clarity
(contract-call? .solivagant match-orders
  u1  ;; maker-order (buy)
  u2) ;; taker-order (sell)
;; Returns: (ok u1) - match-id
```

**Step 6: Settlement**
Both parties settle the trade:
```clarity
;; Maker settles
(contract-call? .solivagant settle-trade u1)
;; Returns: (ok {settled: false, volume: u0})

;; Taker settles
(contract-call? .solivagant settle-trade u1)
;; Returns: (ok {settled: true, volume: u1000000})
```

## Use Cases

### Institutional Trading
Large fund managers can execute significant positions without:
- Broadcasting trading intentions to the market
- Causing adverse price movements
- Suffering from front-running bots
- Revealing portfolio rebalancing strategies

### OTC Desk Automation
Over-the-counter desks can programmatically:
- Match large block trades
- Provide liquidity with privacy guarantees
- Settle trades with on-chain finality
- Reduce counterparty risk through collateralization

### Whale Protection
High-net-worth individuals benefit from:
- Hidden order books preventing copycat trading
- Time-delayed reveals allowing strategic positioning
- Slippage protection through limit orders
- Reputation building for better future terms

### Market Maker Operations
Professional market makers gain:
- Privacy for inventory management
- Protection from toxic order flow
- Lower adverse selection risk
- Fee tier advantages for high volumes

## Security Considerations

### Commitment Scheme Security
The SHA-256 hash ensures computational infeasibility of:
- Pre-image attacks (deriving order from hash)
- Collision attacks (creating fake orders with same hash)
- Rainbow table attacks (salt provides uniqueness)

### Economic Security
- **Collateral Requirements**: 110% over-collateralization prevents spam and ensures skin-in-the-game
- **Time Locks**: Multi-phase system prevents rush attacks and gives fair participation windows
- **Expiration Mechanisms**: Automatic cleanup of stale orders prevents state bloat

### Operational Security
- **Emergency Pause**: Admin can halt trading during security incidents
- **Token Whitelisting**: Prevents interaction with malicious or incompatible assets
- **Access Controls**: Function-level permissions prevent unauthorized operations

## Gas Efficiency

### Storage Optimization
- Commitment hashes reduce on-chain data to 32 bytes
- Lazy settlement only stores match data when needed
- Efficient map key structures minimize lookups

### Computation Optimization
- No unbounded loops or iterations
- Minimal on-chain validation (most done during reveal)
- Batch operations where possible

### Cost Estimates
- **Commit Order**: ~5,000 gas
- **Reveal Order**: ~8,000 gas
- **Match Orders**: ~6,000 gas
- **Settle Trade**: ~10,000 gas per party

## Protocol Economics

### Fee Structure
- **Maker Fee**: 0.10% (10 basis points)
- **Taker Fee**: 0.15% (15 basis points)
- **Fee Distribution**: 100% to protocol treasury

### Revenue Model
With $10M daily volume:
- Daily fees: ~$12,500
- Annual fees: ~$4.5M
- Sustainable protocol development funding

### Future Enhancements
- Tiered fee structure based on reputation
- Volume-based discounts for high-frequency traders
- Governance token distribution to users
- Liquidity mining incentives

## Integration Guide

### For Wallets
```javascript
// Example wallet integration
async function createDarkPoolOrder(wallet, orderParams) {
  // 1. Generate salt and commitment
  const salt = generateRandomSalt();
  const commitment = computeCommitment(orderParams, salt);
  
  // 2. Deposit collateral if needed
  await wallet.callContract('solivagant', 'deposit-collateral', [
    orderParams.collateralToken,
    orderParams.collateralAmount
  ]);
  
  // 3. Submit commitment
  const orderId = await wallet.callContract('solivagant', 'commit-order', [
    commitment,
    orderParams.collateralAmount,
    orderParams.collateralToken
  ]);
  
  // 4. Store salt securely for later reveal
  await wallet.storage.set(`order-${orderId}-salt`, salt);
  
  return orderId;
}
```

### For Market Makers
```javascript
// Automated matching service
class DarkPoolMatcher {
  async scanRevealedOrders() {
    const buyOrders = await this.getOrdersBySide('buy');
    const sellOrders = await this.getOrdersBySide('sell');
    
    for (const buy of buyOrders) {
      for (const sell of sellOrders) {
        if (this.isCompatible(buy, sell)) {
          await this.submitMatch(buy.id, sell.id);
        }
      }
    }
  }
  
  isCompatible(buy, sell) {
    return buy.tokenIn === sell.tokenOut &&
           buy.tokenOut === sell.tokenIn &&
           buy.limitPrice >= sell.limitPrice;
  }
}
```

### For DApps
```javascript
// React integration example
import { useConnect } from '@stacks/connect-react';

function DarkPoolInterface() {
  const { doContractCall } = useConnect();
  
  const commitOrder = async (orderData) => {
    await doContractCall({
      contractAddress: 'SP2....',
      contractName: 'solivagant',
      functionName: 'commit-order',
      functionArgs: [
        bufferCV(orderData.commitment),
        uintCV(orderData.collateral),
        principalCV(orderData.token)
      ]
    });
  };
  
  return <OrderForm onSubmit={commitOrder} />;
}
```

## Comparison to Traditional Dark Pools

| Feature | Traditional Dark Pool | Solivagant |
|---------|---------------------|------------|
| **Trust Model** | Centralized operator | Trust-minimized smart contract |
| **Transparency** | Opaque operations | Auditable on-chain code |
| **Accessibility** | Institutional only | Permissionless for all |
| **Settlement** | T+2 clearing | Instant on-chain finality |
| **Custody** | Third-party custodian | Self-custodial with collateral |
| **Geographic** | Jurisdiction-limited | Global 24/7 access |
| **Fees** | 0.5-2% per trade | 0.10-0.15% per trade |

## Future Roadmap

### Phase 1: Core Functionality (Current)
- ✅ Commitment-reveal mechanism
- ✅ Order matching system
- ✅ Collateral management
- ✅ Settlement automation

### Phase 2: Enhanced Privacy
- 🔲 Zero-knowledge proofs for order validation
- 🔲 Pedersen commitments for amount hiding
- 🔲 Ring signatures for trader anonymity
- 🔲 Stealth addresses for settlement

### Phase 3: Advanced Features
- 🔲 Partial fill support
- 🔲 Time-weighted average price (TWAP) orders
- 🔲 Iceberg order splitting
- 🔲 Cross-chain settlement via bridges

### Phase 4: Ecosystem Integration
- 🔲 Integration with major Stacks DEXes
- 🔲 Price oracle for fair value calculation
- 🔲 API for algorithmic trading
- 🔲 Mobile app for retail access

### Phase 5: Governance & Tokenomics
- 🔲 Protocol governance token launch
- 🔲 Fee discount for token holders
- 🔲 Liquidity mining programs
- 🔲 Community treasury management

