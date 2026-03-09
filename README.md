# AsterSwap V2 Contracts

Uniswap V2 core + periphery contracts, migrated to **Solidity 0.8.20** and **Foundry** for the AsterSwap DEX on Aster L1.

## What's Here

| Contract | Description |
|---|---|
| `UniswapV2Factory` | Deploys new pairs via CREATE2 |
| `UniswapV2Pair` | AMM pair — swap, mint, burn, skim, sync |
| `UniswapV2ERC20` | LP token (ERC20 + EIP-2612 permit) |
| `UniswapV2Router01` | Router: add/remove liquidity, swap |
| `UniswapV2Router02` | Router v2: fee-on-transfer token support |
| `UniswapV2Migrator` | V1 → V2 migration helper |

## Setup

```bash
forge install
forge build
forge test
```

## Migration Notes (from original Uniswap V2)

- All contracts upgraded from Solidity 0.5.16/0.6.6 → **0.8.20**
- Replaced `uint(-1)` with `type(uint256).max`
- Removed `public` visibility from constructors
- Intentional overflows wrapped in `unchecked {}` (price accumulators, timestamp)
- `IUniswapV2Pair` now extends `IUniswapV2ERC20` (removes duplicate event declarations)
- `chainid` opcode → `block.chainid`
- SafeMath removed (native 0.8 overflow protection)
- Local copies of `solidity-lib` helpers (FullMath, FixedPoint, TransferHelper, etc.) fixed for 0.8

## TODO for AsterSwap

- [ ] Update `INIT_CODE_HASH` in `UniswapV2Library.sol` after deployment
- [ ] Set Aster L1 chain ID in deployment scripts
- [ ] Deploy WETH equivalent (Wrapped ASTER) contract
- [ ] Add deployment scripts for Aster L1
