export XCHAIN_AMOUNT_WEI=1000000000000
# Recipient address in bytes32 format
export RECIPIENT_BYTES32=0x000000000000000000000000f39Fd6e51aad88F6F4ce6aB8827279cffFb92266
# EspHypNative address
export SOURCE_NATIVE_TOKEN_ADDRESS=0x82EdA215Fa92B45a3a76837C65Ab862b6C7564a8
export RPC_URL=http://localhost:8545
export PRIVATE_KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80

# Price of the NFT + gas fees to pay for cross-chain transaction
PAY_GAS_FEES=$(cast --to-wei 0.1 ether)
TOTAL_VALUE=$((XCHAIN_AMOUNT_WEI + PAY_GAS_FEES))

DATA=$(cast calldata "initiateCrossChainNftPurchase(bytes32)" $RECIPIENT_BYTES32)

cast send $SOURCE_NATIVE_TOKEN_ADDRESS \
  "$DATA" \
  --private-key $PRIVATE_KEY \
  --value $TOTAL_VALUE \
  --rpc-url $RPC_URL -vvv