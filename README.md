# Lend — JVERA Lending Protocol

Smart contracts for the **JVERA Lending Protocol**: a collateralized lending protocol on Ethereum. Users deposit ERC20 tokens as collateral and can borrow **JVERA** (base asset with mint capability) up to a limit determined by their collateral and credit score.

[![Repository](https://img.shields.io/badge/github-JVeraPTY%2FJVERA--Lending--Protocol-blue)](https://github.com/JVeraPTY/JVERA-Lending-Protocol)

## Stack

- **Framework**: Hardhat
- **Language**: Solidity 0.8.24
- **Libraries**: OpenZeppelin Contracts Upgradeable v5

## Project Structure

```
Lend/
├── contracts/
│   ├── JVERALending.sol          # Main lending contract (active)
│   ├── interfaces/
│   │   ├── IJVERA.sol            # Base token interface (mint)
│   │   └── ILending.sol
│   ├── mocks/
│   │   └── JVERAMock.sol         # ERC20 mock for tests (implements IJVERA)
│   ├── OnChainNFT.sol            # ERC721 (commented out)
│   ├── LendingCore.sol
│   ├── LendingFactory.sol
│   ├── LendingStorage.sol
│   ├── Configurator.sol
│   ├── ConfiguratorProxy.sol
│   └── ConfiguratorStorage.sol
├── test/
│   └── Lending-test.js
├── hardhat.config.js
└── package.json
```

## Main Contract: JVERALending

- **Pattern**: UUPS upgradeable, Pausable, AccessControl (OpenZeppelin)
- **Storage**: Fixed slot pattern ("diamond-style") via `JVERALendingStorage` to avoid collisions during upgrades
- **Base Asset**: `BASE_ASSET` implements `IJVERA` with `mint(amount, addr)`

### User Flow

1. **Supply** — User calls `supply(asset, amount)` with a supported ERC20. The contract holds the collateral and associates it with `msg.sender`.
2. **Borrow** — With sufficient collateral and credit score, user calls `borrow(amount, loanLength)` (term in months, 3–12). The contract mints JVERA to the user and registers the loan.
3. **Repay** — User repays with `repayLoan(amount)`. Accepts exact monthly installments or multiples; includes grace period (72h) and penalties for missed months.

### Parameters

| Parameter | Value |
|-----------|-------|
| Grace period | 72 hours |
| Loan term | 3–12 months |
| Monthly interest rate | 5% (500 basis points) |
| Credit score | Weighted sum (weights must total 100); compared against `threshold` (e.g. 1000) |

## Quick Start

### Install

```bash
npm install
```

### Compile

```bash
npx hardhat compile
```

### Test

```bash
npx hardhat test
```

## Useful Commands

```bash
npm test                    # Run tests (via Hardhat)
npx hardhat test            # Same as above
npx hardhat compile         # Compile contracts
npx hardhat accounts        # List accounts (local task)
```

## Technical Configuration

- **Solidity**: 0.8.24, optimizer 200 runs
- **Default network**: Hardhat network
- **Plugins**: hardhat-upgrades, etherscan, gas-reporter, contract-sizer, chai matchers

## Development Notes

- Some contracts (`LendingCore`, `LendingFactory`, `Configurator*`, etc.) are placeholders; the active flow is in `JVERALending` + `IJVERA` + mock.
- Custom errors use the `JVERALending_` prefix (e.g. `JVERALending_AlreadyBorrowed`, `JVERALending_Not_Enough_Credit_Score`).
- For production: restrict `_authorizeUpgrade` and add access control to `setCreditScore` / `setCreditScoreWeight`.

## License

ISC
