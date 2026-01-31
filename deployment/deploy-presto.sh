#!/usr/bin/env bash
set -euo pipefail

echo "☕ Deploying Presto"

# ---- helpers ----

require() {
  if [[ -z "${!1:-}" ]]; then
    echo "❌ Missing env var: $1"
    exit 1
  fi
}

ENV_FILE="../contracts/.env"

append_env() {
  local key=$1
  local value=$2
  echo "export ${key}=${value}" >> "$ENV_FILE"
  export "${key}=${value}"   # 👈 important
  echo "✓ ${key}=${value}"
}

OUT_DIR="hyperlane/chains"
SOURCE_ADDR_FILE="$OUT_DIR/source/addresses.yaml"
DESTINATION_ADDR_FILE="$OUT_DIR/destination/addresses.yaml"

mkdir -p "$OUT_DIR"

# ---- load env ----
source ../contracts/.env

RELAYER_ADDRESS=$VALIDATOR_ADDRESS

# ---- required vars ----
require DEPLOYER_PRIVATE_KEY
require DEPLOYER_ADDRESS
require SOURCE_CHAIN_RPC_URL
require DESTINATION_CHAIN_RPC_URL
require SOURCE_CHAIN_ID
require DESTINATION_CHAIN_ID

TMP_OUT=$(mktemp)

# ------------------------------------------------------------------------------
# 1. Generate + Deploy Hyperlane Core (source + destination)
# ------------------------------------------------------------------------------

CORE_DIR="hyperlane/chains"

generate_core_config() {
  local chain=$1

  local TEMPLATE="$CORE_DIR/$chain/core-config-template.yaml"
  local OUTPUT="$CORE_DIR/$chain/core-config.yaml"

  echo "🛠  Generating core-config.yaml for $chain"

  cp "$TEMPLATE" "$OUTPUT"

  yq -i "
    .owner = \"${DEPLOYER_ADDRESS}\" |
    .defaultIsm.relayer = \"${RELAYER_ADDRESS}\" |

    .defaultHook.hooks[].owner = \"${DEPLOYER_ADDRESS}\" |
    .defaultHook.hooks[].beneficiary = \"${DEPLOYER_ADDRESS}\" |
    .defaultHook.hooks[].oracleKey = \"${DEPLOYER_ADDRESS}\" |

    .requiredHook.owner = \"${DEPLOYER_ADDRESS}\" |
    .requiredHook.beneficiary = \"${DEPLOYER_ADDRESS}\" |
    .requiredHook.oracleKey = \"${DEPLOYER_ADDRESS}\" |

    .proxyAdmin.owner = \"${DEPLOYER_ADDRESS}\"
  " "$OUTPUT"

  echo "✅ Generated $OUTPUT"
}

# ------------------------------------------------------------------------------
# Source chain
# ------------------------------------------------------------------------------

generate_core_config source

echo "🚀 Deploying Hyperlane core (source)..."

hyperlane core deploy \
  --config hyperlane/chains/source/core-config.yaml \
  | tee "$TMP_OUT"

echo "📝 Writing addresses to $SOURCE_ADDR_FILE"

sed -n '/Core contract deployments complete:/,$p' "$TMP_OUT" \
  | tail -n +2 \
  | sed 's/^ *//' \
  > "$SOURCE_ADDR_FILE"

rm "$TMP_OUT"

if [[ ! -s "$SOURCE_ADDR_FILE" ]]; then
  echo "❌ Failed to generate source addresses.yaml"
  exit 1
fi

SOURCE_MAILBOX=$(yq '.mailbox' "$SOURCE_ADDR_FILE")
SOURCE_PROXY_ADMIN=$(yq '.proxyAdmin' "$SOURCE_ADDR_FILE")

append_env SOURCE_MAILBOX_ADDRESS "$SOURCE_MAILBOX"
append_env SOURCE_PROXY_ADMIN_ADDRESS "$SOURCE_PROXY_ADMIN"

# ------------------------------------------------------------------------------
# Destination chain
# ------------------------------------------------------------------------------

generate_core_config destination

echo "🚀 Deploying Hyperlane core (destination)..."

hyperlane core deploy \
  --config hyperlane/chains/destination/core-config.yaml \
  | tee "$TMP_OUT"

echo "📝 Writing addresses to $DESTINATION_ADDR_FILE"

sed -n '/Core contract deployments complete:/,$p' "$TMP_OUT" \
  | tail -n +2 \
  | sed 's/^ *//' \
  > "$DESTINATION_ADDR_FILE"

rm "$TMP_OUT"

if [[ ! -s "$DESTINATION_ADDR_FILE" ]]; then
  echo "❌ Failed to generate destination addresses.yaml"
  exit 1
fi

DESTINATION_MAILBOX=$(yq '.mailbox' "$DESTINATION_ADDR_FILE")
DESTINATION_PROXY_ADMIN=$(yq '.proxyAdmin' "$DESTINATION_ADDR_FILE")

append_env DESTINATION_MAILBOX_ADDRESS "$DESTINATION_MAILBOX"
append_env DESTINATION_PROXY_ADMIN_ADDRESS "$DESTINATION_PROXY_ADMIN"


# ------------------------------------------------------------------------------
# 2. Generate Hyperlane Warp Route deploy configs from templates
# ------------------------------------------------------------------------------

require RELAYER_ADDRESS
require SOURCE_PROXY_ADMIN_ADDRESS
require DESTINATION_PROXY_ADMIN_ADDRESS

WARP_DIR="hyperlane/deployments/warp_routes/ETH"

SOURCE_TEMPLATE="$WARP_DIR/source-deploy-template.yaml"
DEST_TEMPLATE="$WARP_DIR/destination-deploy-template.yaml"

SOURCE_OUT="$WARP_DIR/source-deploy.yaml"
DEST_OUT="$WARP_DIR/destination-deploy.yaml"

generate_warp_config() {
  local template=$1
  local output=$2
  local source_proxy=$3
  local destination_proxy=$4

  echo "🛠  Generating $(basename "$output") from template"
  echo "   - source_proxy_admin: $source_proxy"
  echo "   - destination_proxy_admin: $destination_proxy"

  cp "$template" "$output"

  yq -i "
    .destination.interchainSecurityModule.relayer = \"${RELAYER_ADDRESS}\" |
    .destination.owner = \"${DEPLOYER_ADDRESS}\" |
    .destination.proxyAdmin.address = \"${destination_proxy}\" |
    .destination.proxyAdmin.owner = \"${DEPLOYER_ADDRESS}\" |

    .source.interchainSecurityModule.relayer = \"${RELAYER_ADDRESS}\" |
    .source.owner = \"${DEPLOYER_ADDRESS}\" |
    .source.proxyAdmin.address = \"${source_proxy}\" |
    .source.proxyAdmin.owner = \"${DEPLOYER_ADDRESS}\"
  " "$output"

  echo "✅ Generated $output"
}

generate_warp_config \
  "$SOURCE_TEMPLATE" \
  "$SOURCE_OUT" \
  "$SOURCE_PROXY_ADMIN_ADDRESS" \
  "$DESTINATION_PROXY_ADMIN_ADDRESS"

generate_warp_config \
  "$DEST_TEMPLATE" \
  "$DEST_OUT" \
  "$SOURCE_PROXY_ADMIN_ADDRESS" \
  "$DESTINATION_PROXY_ADMIN_ADDRESS"

# ------------------------------------------------------------------------------
# 3. Deploy Hyperlane Warp Routes (source)
# ------------------------------------------------------------------------------

echo "🚀 Deploying Hyperlane Warp Routes"

hyperlane warp deploy --registry hyperlane

DEST_WARP_CONFIG="hyperlane/deployments/warp_routes/ETH/destination-config.yaml"

if [[ ! -f "$DEST_WARP_CONFIG" ]]; then
  echo "❌ Warp deploy did not produce $DEST_WARP_CONFIG"
  exit 1
fi

echo "✅ Warp Routes deployed"

echo "🔍 Extracting Warp Route token addresses"

SOURCE_NATIVE_TOKEN_ADDRESS=$(
  yq -r '.tokens[] | select(.standard == "EvmHypNative") | .addressOrDenom' \
  "$DEST_WARP_CONFIG"
)

DESTINATION_SYN_TOKEN_ADDRES=$(
  yq -r '.tokens[] | select(.standard == "EvmHypSynthetic") | .addressOrDenom' \
  "$DEST_WARP_CONFIG"
)

if [[ -z "$SOURCE_NATIVE_TOKEN_ADDRESS" || "$SOURCE_NATIVE_TOKEN_ADDRESS" == "null" ]]; then
  echo "❌ Failed to extract SOURCE_NATIVE_TOKEN_ADDRESS"
  exit 1
fi

if [[ -z "$DESTINATION_SYN_TOKEN_ADDRES" || "$DESTINATION_SYN_TOKEN_ADDRES" == "null" ]]; then
  echo "❌ Failed to extract DESTINATION_SYN_TOKEN_ADDRES"
  exit 1
fi

append_env SOURCE_NATIVE_TOKEN_ADDRESS "$SOURCE_NATIVE_TOKEN_ADDRESS"
append_env DESTINATION_SYN_TOKEN_ADDRES "$DESTINATION_SYN_TOKEN_ADDRES"

echo "✅ Extracted Warp Route tokens"

# ------------------------------------------------------------------------------
# 4. Deploy Hyperlane Warp Routes (destination)
# ------------------------------------------------------------------------------

echo "🚀 Deploying Hyperlane Warp Routes (destination)"

hyperlane warp deploy --registry hyperlane

SOURCE_WARP_CONFIG="hyperlane/deployments/warp_routes/ETH/source-config.yaml"

if [[ ! -f "$SOURCE_WARP_CONFIG" ]]; then
  echo "❌ Warp deploy did not produce $SOURCE_WARP_CONFIG"
  exit 1
fi

echo "✅ Warp Routes deployed"

echo "🔍 Extracting Warp Route token addresses"

SOURCE_NATIVE_TOKEN_ADDRESS=$(
  yq -r '.tokens[] | select(.standard == "EvmHypNative") | .addressOrDenom' \
  "$DEST_WARP_CONFIG"
)

DESTINATION_SYN_TOKEN_ADDRES=$(
  yq -r '.tokens[] | select(.standard == "EvmHypSynthetic") | .addressOrDenom' \
  "$DEST_WARP_CONFIG"
)

if [[ -z "$SOURCE_NATIVE_TOKEN_ADDRESS" || "$SOURCE_NATIVE_TOKEN_ADDRESS" == "null" ]]; then
  echo "❌ Failed to extract SOURCE_NATIVE_TOKEN_ADDRESS"
  exit 1
fi

if [[ -z "$DESTINATION_SYN_TOKEN_ADDRES" || "$DESTINATION_SYN_TOKEN_ADDRES" == "null" ]]; then
  echo "❌ Failed to extract DESTINATION_SYN_TOKEN_ADDRES"
  exit 1
fi

append_env SOURCE_NATIVE_TOKEN_ADDRESS "$SOURCE_NATIVE_TOKEN_ADDRESS"
append_env DESTINATION_SYN_TOKEN_ADDRES "$DESTINATION_SYN_TOKEN_ADDRES"

echo "✅ Extracted Warp Route tokens"

# ------------------------------------------------------------------------------
# 6. Deploy NFT contract (MockERC721) on SOURCE chain
# ------------------------------------------------------------------------------

echo "🖼️  Deploying MockERC721 on SOURCE chain"

NFT_DEPLOY_OUT=$(mktemp)

# Move into Foundry contracts directory
pushd ../contracts >/dev/null

forge create MockERC721 \
  --rpc-url "$SOURCE_CHAIN_RPC_URL" \
  --private-key "$DEPLOYER_PRIVATE_KEY" \
  --broadcast \
  --via-ir \
  --constructor-args "$DEPLOYER_ADDRESS" \
  | tee "$NFT_DEPLOY_OUT"

# Return to previous directory
popd >/dev/null

SOURCE_MARKETPLACE_ADDRESS=$(
  sed -n 's/^Deployed to: //p' "$NFT_DEPLOY_OUT" | tail -n 1
)

rm "$NFT_DEPLOY_OUT"

if [[ -z "$SOURCE_MARKETPLACE_ADDRESS" ]]; then
  echo "❌ Failed to extract SOURCE_MARKETPLACE_ADDRESS"
  exit 1
fi

append_env SOURCE_MARKETPLACE_ADDRESS "$SOURCE_MARKETPLACE_ADDRESS"

echo "✅ MockERC721 deployed on SOURCE chain"
echo "   - SOURCE_MARKETPLACE_ADDRESS=$SOURCE_MARKETPLACE_ADDRESS"

# ------------------------------------------------------------------------------
# 7. Deploy NFT contract (MockERC721) on DESTINATION chain
# ------------------------------------------------------------------------------

echo "🖼️  Deploying MockERC721 on DESTINATION chain"

NFT_DEPLOY_OUT=$(mktemp)

# Move into Foundry contracts directory
pushd ../contracts >/dev/null

forge create MockERC721 \
  --rpc-url "$DESTINATION_CHAIN_RPC_URL" \
  --private-key "$DEPLOYER_PRIVATE_KEY" \
  --broadcast \
  --via-ir \
  --constructor-args "$DEPLOYER_ADDRESS" \
  | tee "$NFT_DEPLOY_OUT"

# Return to previous directory
popd >/dev/null

DESTINATION_MARKETPLACE_ADDRESS=$(
  sed -n 's/^Deployed to: //p' "$NFT_DEPLOY_OUT" | tail -n 1
)

rm "$NFT_DEPLOY_OUT"

if [[ -z "$DESTINATION_MARKETPLACE_ADDRESS" ]]; then
  echo "❌ Failed to extract DESTINATION_MARKETPLACE_ADDRESS"
  exit 1
fi

append_env DESTINATION_MARKETPLACE_ADDRESS "$DESTINATION_MARKETPLACE_ADDRESS"

echo "✅ MockERC721 deployed on DESTINATION chain"
echo "   - DESTINATION_MARKETPLACE_ADDRESS=$DESTINATION_MARKETPLACE_ADDRESS"

# ------------------------------------------------------------------------------
# 8. Upgrade Warp Route: SOURCE -> DESTINATION (EspHypNative)
# ------------------------------------------------------------------------------

echo "🔧 Upgrading SOURCE -> DESTINATION path (EspHypNative)"

# ---- required vars for this step ----
require SOURCE_CHAIN_RPC_URL
require SOURCE_MAILBOX_ADDRESS
require SOURCE_PROXY_ADMIN_ADDRESS
require SOURCE_NATIVE_TOKEN_ADDRESS
require DESTINATION_CHAIN_ID
require NFT_SALE_PRICE_WEI
require DEPLOYER_PRIVATE_KEY

ESP_NATIVE_DEPLOY_OUT=$(mktemp)

# Deploy EspHypNative on SOURCE chain
pushd ../contracts >/dev/null

forge create src/EspHypNative.sol:EspHypNative \
  --private-key "$DEPLOYER_PRIVATE_KEY" \
  --broadcast \
  --via-ir \
  --rpc-url "$SOURCE_CHAIN_RPC_URL" \
  --constructor-args 1 "$SOURCE_MAILBOX_ADDRESS" \
  | tee "$ESP_NATIVE_DEPLOY_OUT"

popd >/dev/null

SOURCE_NATIVE_ADDRESS=$(
  sed -n 's/^Deployed to: //p' "$ESP_NATIVE_DEPLOY_OUT" | tail -n 1
)

rm "$ESP_NATIVE_DEPLOY_OUT"

if [[ -z "$SOURCE_NATIVE_ADDRESS" ]]; then
  echo "❌ Failed to extract SOURCE_NATIVE_ADDRESS"
  exit 1
fi

append_env SOURCE_NATIVE_ADDRESS "$SOURCE_NATIVE_ADDRESS"

echo "✅ EspHypNative deployed on SOURCE chain"
echo "   - SOURCE_NATIVE_ADDRESS=$SOURCE_NATIVE_ADDRESS"

echo "🧾 Preparing initializeV2 calldata"

echo "DESTINATION_CHAIN_ID: $DESTINATION_CHAIN_ID"

INITIALIZE_DATA=$(cast calldata "initializeV2(uint256,uint32)" \
  $NFT_SALE_PRICE_WEI $DESTINATION_CHAIN_ID)

if [[ -z "$INITIALIZE_DATA" ]]; then
  echo "❌ Failed to generate INITIALIZE_DATA"
  exit 1
fi

echo "🚀 Executing upgradeAndCall on SOURCE ProxyAdmin"

echo "SOURCE_PROXY_ADMIN_ADDRESS: $SOURCE_PROXY_ADMIN_ADDRESS"
echo "SOURCE_NATIVE_TOKEN_ADDRESS: $SOURCE_NATIVE_TOKEN_ADDRESS"
echo "SOURCE_NATIVE_ADDRESS: $SOURCE_NATIVE_ADDRESS" 

cast send "$SOURCE_PROXY_ADMIN_ADDRESS" \
  "upgradeAndCall(address,address,bytes)" \
  "$SOURCE_NATIVE_TOKEN_ADDRESS" \
  "$SOURCE_NATIVE_ADDRESS" \
  "$INITIALIZE_DATA" \
  --rpc-url "$SOURCE_CHAIN_RPC_URL" \
  --private-key "$DEPLOYER_PRIVATE_KEY"

echo "✅ SOURCE"

# ------------------------------------------------------------------------------
# 9. Upgrade Warp Route: SOURCE -> DESTINATION (EspHypERC20 on DESTINATION)
# ------------------------------------------------------------------------------

echo "🔧 Upgrading SOURCE -> DESTINATION path (EspHypERC20)"

# ---- required vars for this step ----
require DESTINATION_CHAIN_RPC_URL
require DESTINATION_MAILBOX_ADDRESS
require DESTINATION_PROXY_ADMIN_ADDRESS
require DESTINATION_SYN_TOKEN_ADDRES
require DESTINATION_MARKETPLACE_ADDRESS
require TREASURY_ADDRESS
require SOURCE_CHAIN_ID
require BRIDGE_BACK_PAYMENT_AMOUNT_WEI
require DEPLOYER_PRIVATE_KEY
require DEPLOYER_ADDRESS

ESP_ERC20_DEPLOY_OUT=$(mktemp)

# Deploy EspHypERC20 on DESTINATION chain
pushd ../contracts >/dev/null

forge create src/EspHypERC20.sol:EspHypERC20 \
  --private-key "$DEPLOYER_PRIVATE_KEY" \
  --broadcast \
  --via-ir \
  --rpc-url "$DESTINATION_CHAIN_RPC_URL" \
  --constructor-args 18 1 "$DESTINATION_MAILBOX_ADDRESS" \
  --from "$DEPLOYER_ADDRESS" \
  | tee "$ESP_ERC20_DEPLOY_OUT"

popd >/dev/null

DESTINATION_ERC20_ADDRESS=$(
  sed -n 's/^Deployed to: //p' "$ESP_ERC20_DEPLOY_OUT" | tail -n 1
)

rm "$ESP_ERC20_DEPLOY_OUT"

if [[ -z "$DESTINATION_ERC20_ADDRESS" ]]; then
  echo "❌ Failed to extract DESTINATION_ERC20_ADDRESS"
  exit 1
fi

append_env DESTINATION_ERC20_ADDRESS "$DESTINATION_ERC20_ADDRESS"

echo "✅ EspHypERC20 deployed on DESTINATION chain"
echo "   - DESTINATION_ERC20_ADDRESS=$DESTINATION_ERC20_ADDRESS"

echo "🧾 Preparing EspHypERC20 initializeV2 calldata"

INITIALIZE_DATA=$(
  cast calldata "initializeV2(address,address,uint32,uint256)" \
    "$DESTINATION_MARKETPLACE_ADDRESS" \
    "$TREASURY_ADDRESS" \
    "$SOURCE_CHAIN_ID" \
    "$BRIDGE_BACK_PAYMENT_AMOUNT_WEI"
)

if [[ -z "$INITIALIZE_DATA" ]]; then
  echo "❌ Failed to generate EspHypERC20 INITIALIZE_DATA"
  exit 1
fi

echo "🚀 Executing upgradeAndCall on DESTINATION ProxyAdmin"

cast send "$DESTINATION_PROXY_ADMIN_ADDRESS" \
  "upgradeAndCall(address,address,bytes)" \
  "$DESTINATION_SYN_TOKEN_ADDRES" \
  "$DESTINATION_ERC20_ADDRESS" \
  "$INITIALIZE_DATA" \
  --rpc-url "$DESTINATION_CHAIN_RPC_URL" \
  --private-key "$DEPLOYER_PRIVATE_KEY" \
  --value 0

echo "✅ SOURCE -> DESTINATION EspHypERC20 upgrade completed"


echo "Updating destination domain ID on SOURCE EspHypNative"

cast send "$SOURCE_NATIVE_ADDRESS" \
  "setDestinationDomainId(uint32)" \
  $DESTINATION_CHAIN_ID \
  --rpc-url $SOURCE_CHAIN_RPC_URL \
  --private-key $DEPLOYER_PRIVATE_KEY

echo "Enrolling remote router on SOURCE EspHypNative"


# ------------------------------------------------------------------------------
# ------------------------------------------------------------------------------
# ------------------------------------------------------------------------------
# ------------------------------------------------------------------------------
# ------------------------------------------------------------------------------
# ------------------------------------------------------------------------------

# ------------------------------------------------------------------------------
#  X. Sync Hyperlane addresses.yaml -> infra/config/agent.json
# ------------------------------------------------------------------------------

AGENT_JSON="infra/config/agent.json"
SOURCE_ADDR_YAML="hyperlane/chains/source/addresses.yaml"
DEST_ADDR_YAML="hyperlane/chains/destination/addresses.yaml"

echo "🔁 Syncing Hyperlane addresses into agent.json"

# Helper: convert addresses.yaml -> JSON object
yaml_to_json() {
  local yaml_file=$1
  yq -o=json '.' "$yaml_file"
}

SOURCE_JSON=$(yaml_to_json "$SOURCE_ADDR_YAML")
DEST_JSON=$(yaml_to_json "$DEST_ADDR_YAML")

# Update agent.json using jq
jq \
  --argjson sourceAddrs "$SOURCE_JSON" \
  --argjson destAddrs "$DEST_JSON" \
  '
  .chains.source += {
    staticMerkleRootMultisigIsmFactory: $sourceAddrs.staticMerkleRootMultisigIsmFactory,
    staticMessageIdMultisigIsmFactory: $sourceAddrs.staticMessageIdMultisigIsmFactory,
    staticAggregationIsmFactory: $sourceAddrs.staticAggregationIsmFactory,
    staticAggregationHookFactory: $sourceAddrs.staticAggregationHookFactory,
    domainRoutingIsmFactory: $sourceAddrs.domainRoutingIsmFactory,
    staticMerkleRootWeightedMultisigIsmFactory: $sourceAddrs.staticMerkleRootWeightedMultisigIsmFactory,
    staticMessageIdWeightedMultisigIsmFactory: $sourceAddrs.staticMessageIdWeightedMultisigIsmFactory,
    proxyAdmin: $sourceAddrs.proxyAdmin,
    mailbox: $sourceAddrs.mailbox,
    interchainAccountRouter: $sourceAddrs.interchainAccountRouter,
    validatorAnnounce: $sourceAddrs.validatorAnnounce,
    testRecipient: $sourceAddrs.testRecipient,
    merkleTreeHook: $sourceAddrs.merkleTreeHook,
    interchainGasPaymaster: $sourceAddrs.interchainGasPaymaster
  }
  |
  .chains.destination += {
    staticMerkleRootMultisigIsmFactory: $destAddrs.staticMerkleRootMultisigIsmFactory,
    staticMessageIdMultisigIsmFactory: $destAddrs.staticMessageIdMultisigIsmFactory,
    staticAggregationIsmFactory: $destAddrs.staticAggregationIsmFactory,
    staticAggregationHookFactory: $destAddrs.staticAggregationHookFactory,
    domainRoutingIsmFactory: $destAddrs.domainRoutingIsmFactory,
    staticMerkleRootWeightedMultisigIsmFactory: $destAddrs.staticMerkleRootWeightedMultisigIsmFactory,
    staticMessageIdWeightedMultisigIsmFactory: $destAddrs.staticMessageIdWeightedMultisigIsmFactory,
    proxyAdmin: $destAddrs.proxyAdmin,
    mailbox: $destAddrs.mailbox,
    interchainAccountRouter: $destAddrs.interchainAccountRouter,
    validatorAnnounce: $destAddrs.validatorAnnounce,
    testRecipient: $destAddrs.testRecipient,
    merkleTreeHook: $destAddrs.merkleTreeHook,
    interchainGasPaymaster: $destAddrs.interchainGasPaymaster
  }
  ' "$AGENT_JSON" > "${AGENT_JSON}.tmp"

mv "${AGENT_JSON}.tmp" "$AGENT_JSON"

echo "✅ agent.json updated from addresses.yaml"

echo "Use $SOURCE_NATIVE_TOKEN_ADDRESS to initiate cross-chain NFT purchases!"