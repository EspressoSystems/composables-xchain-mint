The `deploy-presto.sh` script allows you to deploy Presto (the source -> destination path).

**The keys contained in the example `.env` are for testnet purposes only.

## Requirements

- Install Foundry (tested with version `1.4.3-stable`)
- Install the Hyperlane CLI (tested with version `20.1.0`)
- Docker and Docker Compose

Update the `../contracts/.env` file

```yaml
# UPDATE: deployer keys
DEPLOYER_PRIVATE_KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
DEPLOYER_ADDRESS=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266

# UPDATE: Source chain RPC
SOURCE_CHAIN_RPC_URL=http://localhost:8545

# UPDATE: Destination chain RPC
DESTINATION_CHAIN_RPC_URL=http://localhost:8546

# UPDATE: Validator/relayer address
VALIDATOR_ADDRESS=0x70997970C51812dc3A010C7d01b50e0d17dc79C8

# UPDATE: source chain ID
SOURCE_CHAIN_ID=31337

# UPDATE: destination chain ID
DESTINATION_CHAIN_ID=31338

# UPDATE: set to $DEPLOYER_ADDRESS
SOURCE_ISM_ADDRESS=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
# UPDATE: set to $DEPLOYER_ADDRESS
DESTINATION_ISM_ADDRESS=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266

# Env variables for crosschain ETH tokens send
XCHAIN_AMOUNT_WEI=100000000000
TOKENS_RECIPIENT=$DEPLOYER_ADDRESS

NFT_SALE_PRICE_WEI=1000000000000
BRIDGE_BACK_PAYMENT_AMOUNT_WEI=1000000000000

# UPDATE: set to $DEPLOYER_ADDRESS

TREASURY_ADDRESS=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266

BLACKLISTED_NFT_RECIPIENT=0x4b5ea2c96728F6C076cD63E0050B5A420E136e6a

# Espresso Tee Verifier
SOURCE_ESPRESSO_TEE_VERIFIER_ADDRESS=0x0000000000000000000000000000000000000000
DESTINATION_ESPRESSO_TEE_VERIFIER_ADDRESS=0x0000000000000000000000000000000000000000
```

## Deployment

The script will deploy in order:

1. Hyperlane Core on source and destination chain.
2. Hyperlane Warp Routes on source and destination chain.
3. `EspHypNative` (source) and `EspHypERC20` (destination) contracts.
4. `MockERC721` contract.
5. Upgrade of Hyperlane Warp Routes with the Espresso implementations (`EspHypNative` and `EspHypERC20`).

To get started run:

```bash
sh deploy-presto.sh
```

### Hyperlane Core (source)

Select `Testnet` and then `source`:

```bash
☕ Deploying Presto
🛠  Generating core-config.yaml for source
✅ Generated hyperlane/chains/source/core-config.yaml
🚀 Deploying Hyperlane core (source)...
Hyperlane CLI
{"level":30,"time":1769875607366,"pid":62181,"msg":"Your CLI version: 20.1.0, latest version: 23.0.0"}
? Select network type
  Mainnet
❯ Testnet
```

Now input the deploy private key (use always the same for all contracts)

```bash
✔ Select chain to connect: source
? Please enter the private key for chain source (will be re-used for other
chains with the same protocol type) [input is masked]
```

Accept the deployment plan. It will be deployed on the source chain.

### Hyperlane Core (destination)

Now, do the same for the destination chain. Select `Testnet` and then `destination`:

```bash
✅ Generated hyperlane/chains/destination/core-config.yaml
🚀 Deploying Hyperlane core (destination)...
Hyperlane CLI
{"level":30,"time":1769875778857,"pid":63821,"msg":"Your CLI version: 20.1.0, latest version: 23.0.0"}
? Select network type
  Mainnet
❯ Testnet
```

Now input the deployer private key

```bash
✔ Select chain to connect: destination
? Please enter the private key for chain source (will be re-used for other
chains with the same protocol type) [input is masked]
```

Accept the deployment plan. It will be deployed on the source chain.

### Hyperlane Warp Routes (destination)

Select `ETH/destination`

```bash
✅ Generated hyperlane/deployments/warp_routes/ETH/destination-deploy.yaml
🚀 Deploying Hyperlane Warp Routes
Hyperlane CLI
{"level":30,"time":1769875896743,"pid":64989,"msg":"Your CLI version: 20.1.0, latest version: 23.0.0"}
? Select a warp route: 
❯ ETH/destination
  ETH/source
```

Now input the deployer private key

```bash
✔ Select a warp route: ETH/destination
? Please enter the private key for chain destination (will be re-used for other chains with the same protocol type)
```

Accept the deployment plan. It will be deployed on the source chain.

### Hyperlane Warp Routes (source)


Select `ETH/destination`

```bash
✅ Generated hyperlane/deployments/warp_routes/ETH/destination-deploy.yaml
🚀 Deploying Hyperlane Warp Routes
Hyperlane CLI
{"level":30,"time":1769875896743,"pid":64989,"msg":"Your CLI version: 20.1.0, latest version: 23.0.0"}
? Select a warp route: 
  ETH/destination
❯ ETH/source
```

Now input the deployer private key

```bash
✔ Select a warp route: ETH/source
? Please enter the private key for chain destination (will be re-used for other chains with the same protocol type)
```

Accept the deployment plan. It will be deployed on the source chain.


Now, the script will deploy and upgrade the rest of contracts.

### Hyperlane Infra

To run the validator and relayer, move to the `infra` folder and run `docker-compose up -d`.

You can find the configuration file at `infra/config/agent.json`. You have to update this file with the correct relayer private key, RPC URLs, chain IDs, etc. The script should automatically update the Hyperlane core addresses.

New messages will appear in the `checkpoints` directory.

### Interact with Presto

Once the deployment is finished, you can interact with the `EspHypNative` contract to send cross-chain messages. The `send.sh` provides an example.