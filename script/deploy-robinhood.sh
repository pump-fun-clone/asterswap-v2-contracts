#!/usr/bin/env bash
# Deploy AsterSwap V2 to Robinhood testnet (chain 46630).
#
# Prereqs:
#   1. cp .env.example .env — fill DEPLOYER_PRIVATE_KEY and WETH_ADDRESS
#   2. forge build (updates INIT_CODE_HASH in UniswapV2Library.sol first)
#
# Usage: bash script/deploy-robinhood.sh

set -euo pipefail
cd "$(dirname "$0")/.."

if [[ ! -f .env ]]; then
  echo "Missing .env — copy .env.example to .env"
  exit 1
fi

set -a
# shellcheck disable=SC1091
source <(sed 's/\r$//' .env)
set +a

: "${DEPLOYER_PRIVATE_KEY:?Set DEPLOYER_PRIVATE_KEY in .env}"
: "${WETH_ADDRESS:?Set WETH_ADDRESS in .env}"

RPC="${ROBINHOOD_RPC_URL:-https://rpc.testnet.chain.robinhood.com}"
CHAIN_ID=46630
DEPLOYER=$(cast wallet address --private-key "$DEPLOYER_PRIVATE_KEY")

COMMON=(
  --rpc-url "$RPC"
  --private-key "$DEPLOYER_PRIVATE_KEY"
  --chain-id "$CHAIN_ID"
  --broadcast
)

deployed_addr() {
  awk '/Deployed to:/ { print $3; exit }'
}

echo "==> Deployer: $DEPLOYER"
echo "==> Balance:  $(cast balance "$DEPLOYER" --rpc-url "$RPC" | xargs cast --to-unit ether)"

if [[ -n "${V2_FACTORY:-}" ]]; then
  FACTORY="$V2_FACTORY"
  echo "==> Factory (skipped — V2_FACTORY set)"
  echo "    $FACTORY"
else
  echo "==> UniswapV2Factory"
  FACTORY=$(forge create src/core/UniswapV2Factory.sol:UniswapV2Factory \
    "${COMMON[@]}" --constructor-args "$DEPLOYER" | deployed_addr)
  echo "    $FACTORY"
fi

if [[ -n "${V2_ROUTER:-}" ]]; then
  ROUTER="$V2_ROUTER"
  echo "==> Router (skipped — V2_ROUTER set)"
  echo "    $ROUTER"
else
  echo "==> UniswapV2Router02"
  ROUTER=$(forge create src/periphery/UniswapV2Router02.sol:UniswapV2Router02 \
    "${COMMON[@]}" --constructor-args "$FACTORY" "$WETH_ADDRESS" | deployed_addr)
  echo "    $ROUTER"
fi

INIT_HASH=$(forge inspect src/core/UniswapV2Pair.sol:UniswapV2Pair bytecode | cast keccak)

echo ""
echo "=== Robinhood testnet V2 addresses ==="
echo "WETH:              $WETH_ADDRESS"
echo "v2Factory:         $FACTORY"
echo "v2Router:          $ROUTER"
echo "v2PairInitCodeHash: $INIT_HASH"
