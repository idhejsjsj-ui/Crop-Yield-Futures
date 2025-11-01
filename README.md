# Crop-Yield-Futures

On-chain futures for crop yields using satellite and weather indices.

## Overview

Crop-Yield-Futures is a blockchain-based financial derivatives platform that enables farmers, traders, and agricultural businesses to hedge against crop yield risks using satellite data and weather indices. This system provides transparent, decentralized futures contracts for agricultural products.

## System Architecture

The platform consists of three core smart contracts working together to provide a complete futures trading system:

### 1. Yield Index Oracle (`yield-index-oracle.clar`)

The Yield Index Oracle combines multiple data sources to calculate a comprehensive yield index:

- **NDVI (Normalized Difference Vegetation Index)**: Satellite-based vegetation health metrics
- **Rainfall Data**: Precipitation measurements from weather stations
- **Temperature Data**: Temperature readings affecting crop growth

The oracle aggregates these inputs into a single yield index score that represents expected crop productivity for a given region and time period.

### 2. Futures Matching (`futures-matching.clar`)

The Futures Matching contract implements an automated market maker (AMM) and order book system for trading crop yield futures:

- **Long Positions**: Traders betting on higher yields
- **Short Positions**: Traders hedging against lower yields
- **Order Book**: Manages bid and ask orders
- **Liquidity Pools**: Enables continuous trading with automated pricing

### 3. Settlement and Margin (`settlement-and-margin.clar`)

The Settlement and Margin contract handles the financial mechanics of futures positions:

- **Mark-to-Market**: Daily position valuation based on current yield indices
- **Margin Calls**: Automatic notifications and liquidations for undercollateralized positions
- **Final Settlement**: Contract expiration and profit/loss distribution

## Use Cases

### Farmers
- Hedge against poor harvest outcomes
- Lock in minimum revenue guarantees
- Protect against weather-related crop failures

### Traders
- Speculate on agricultural market trends
- Arbitrage yield predictions across regions
- Provide liquidity for risk transfer

### Agricultural Businesses
- Manage supply chain risk
- Stabilize input costs
- Hedge bulk purchase agreements

## Technical Features

- **Decentralized Oracle System**: No single point of failure for data feeds
- **Automated Settlement**: Smart contracts execute without intermediaries
- **Transparent Pricing**: All market data visible on-chain
- **Composable Design**: Each contract operates independently with clear interfaces

## Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Basic understanding of Clarity smart contracts
- Stacks wallet for testing

### Installation

1. Clone the repository
2. Navigate to the project directory
3. Run `clarinet check` to verify contract syntax
4. Run `clarinet test` to execute test suites

### Development

Each contract is located in the `contracts/` directory:

```
contracts/
├── yield-index-oracle.clar
├── futures-matching.clar
└── settlement-and-margin.clar
```

### Testing

Tests are located in the `tests/` directory and can be executed with:

```bash
clarinet test
```

## Contract Interactions

1. **Data Submission**: Oracle operators submit yield index data
2. **Position Opening**: Traders create long or short positions via the matching engine
3. **Daily Updates**: Mark-to-market calculations update position values
4. **Margin Management**: Automatic checks prevent undercollateralization
5. **Settlement**: Contracts expire and settle based on final yield indices

## Security Considerations

- All contracts are independently auditable
- No cross-contract dependencies to minimize attack surface
- Margin requirements prevent systemic defaults
- Time-locked settlements ensure fair execution

## Contributing

Contributions are welcome! Please ensure:

- All contracts pass `clarinet check`
- New features include comprehensive tests
- Code follows Clarity best practices

## License

MIT License - see LICENSE file for details

## Support

For questions and support, please open an issue in the GitHub repository.

---

**Disclaimer**: This is experimental software for agricultural risk management. Users should understand the risks involved in futures trading and smart contract interactions.
