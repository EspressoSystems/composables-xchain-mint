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
