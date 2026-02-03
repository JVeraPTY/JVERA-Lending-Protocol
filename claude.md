# Lend — JVERA Lending Protocol

Contexto del proyecto para asistencia con IA (Claude u otros).

## Resumen

**Lend** son los smart contracts del **JVERA Lending Protocol**: un protocolo de préstamos colateralizados en Ethereum. Los usuarios depositan tokens ERC20 como colateral y pueden pedir prestado **JVERA** (activo base, token con `mint`) hasta un monto limitado por su colateral y su puntuación de crédito.

- **Stack**: Hardhat, Solidity 0.8.24, OpenZeppelin Contracts Upgradeable v5
- **Repositorio**: https://github.com/ondecentral/Lend

## Estructura del proyecto

```
Lend/
├── contracts/
│   ├── JVERALending.sol          # Contrato principal de lending (activo)
│   ├── interfaces/
│   │   ├── IJVERA.sol            # Interface del token base (mint)
│   │   └── ILending.sol         # Vacío
│   ├── mocks/
│   │   └── JVERAMock.sol         # ERC20 mock para tests (implementa IJVERA)
│   ├── OnChainNFT.sol           # Comentado: ERC721 identidad/bundle
│   ├── LendingCore.sol          # Vacío
│   ├── LendingFactory.sol       # Vacío
│   ├── LendingStorage.sol       # Vacío
│   ├── Configurator.sol         # Vacío
│   ├── ConfiguratorProxy.sol    # Vacío
│   └── ConfiguratorStorage.sol  # Vacío
├── test/
│   └── Lending-test.js          # Tests con Hardhat + Chai
├── hardhat.config.js
└── package.json
```

## Contrato principal: JVERALending

- **Patrón**: UUPS upgradeable, Pausable, ReentrancyGuard, AccessControl (OpenZeppelin).
- **Almacenamiento**: slot fijo tipo “diamond” (`JVERALendingStorage` en `JVERALendingStorageLocation`) para evitar colisiones en upgrades.
- **Activo base**: `BASE_ASSET` es un contrato que implementa `IJVERA` (función `mint(amount, addr)`).

### Flujo de uso

1. **Supply**: el usuario hace `supply(asset, amount)` con un ERC20 soportado. El contrato guarda el colateral y lo asocia al `msg.sender`.
2. **Borrow**: con colateral y puntuación de crédito suficiente, el usuario llama `borrow(amount, loanLength)` (plazo en meses, 3–12). El contrato mintea JVERA al usuario y registra el préstamo.
3. **Repay**: el usuario paga con `repayLoan(amount)` o con `repayOutstandingLoans()` para liquidar todo en una tx.
4. **Withdraw**: tras repagar (o si no hay préstamo activo), el usuario retira colateral excedente con `withdrawCollateral(asset, amount)`.

### Constantes y parámetros

- `GRACE_PERIOD`: 72 horas.
- `MIN_LOAN_MONTH_LENGTH` / `MAX_LOAN_MONTH_LENGTH`: 3–12 meses.
- `MONTHLY_INTEREST_RATE`: 500 (5% en base 100).
- **Credit score**: suma ponderada (pesos que deben sumar 100): initial, guarantor, payment history, loan utilization, KYC. Se compara con `threshold` (p. ej. 1000) para permitir borrow.

### Funciones implementadas

- `repayOutstandingLoans()` — paga el total pendiente del préstamo en una tx.
- `getCollateralNeededForLoan(amount, loanLength)` — colateral mínimo para un préstamo (view).
- `withdrawCollateral(asset, amount)` — retira colateral libre (sin préstamo activo o excedente).

### Errores personalizados

Nombres con prefijo `JVERALending_`, p. ej. `JVERALending_AlreadyBorrowed`, `JVERALending_Amount_Cannot_Be_Zero`, `JVERALending_Not_Enough_Credit_Score`, etc. Usar estos nombres al escribir tests o integraciones.

## Interfaces y mocks

- **IJVERA**: `mint(uint256 amount, address addr)`.
- **JVERAMock**: ERC20 con `mint(amount, minter)` público; usado en tests como `BASE_ASSET`.

## Tests

- **Framework**: Mocha + Hardhat (ethers, upgrades).
- **Ubicación**: `test/Lending-test.js`.
- **Setup**: se despliega proxy de `JVERALending` con `JVERAMock` como token y como asset soportado; se hace mint y approve para el primer account.
- **Cobertura**: inicialización, supply, borrow, repay, access control, `getCollateralNeededForLoan`, `withdrawCollateral`, `repayOutstandingLoans`, `calculateRepaymentPerMonth`, `setCreditScore`, `setThreshold`, `setCreditScoreWeight`.

Ejecutar tests:

```bash
cd Lend && npx hardhat test
```

## Configuración técnica

- **Solidity**: 0.8.24, optimizer 200 runs.
- **Red por defecto**: Hardhat network (`allowUnlimitedContractSize: true`, timeout largo).
- **Plugins**: hardhat-upgrades (proxies), etherscan, gas-reporter, contract-sizer, chai matchers.

## Convenciones de código

- Solidity: `^0.8.21` en contratos activos; el proyecto compila con 0.8.24.
- Storage en struct en slot fijo; acceso vía `_getJVERALendingStorage()`.
- Eventos: `Supply(supplier, asset, amount)`, `Borrow(borrower, amount)`, `WithdrawCollateral(supplier, asset, amount)`.
- SafeERC20 para transferencias de ERC20 y para IJVERA.

## Notas y limitaciones

1. **Archivos vacíos**: `LendingCore`, `LendingFactory`, `Configurator*`, `LendingStorage`, `ILending` están vacíos; el flujo actual está en `JVERALending` + `IJVERA` + mock.
2. **OnChainNFT**: contrato ERC721 comentado (identidad/bundle de direcciones); no forma parte del flujo actual de tests ni despliegue.
3. **CI (`.github/workflows/test.yml`)**: el workflow usa Hardhat (`npx hardhat compile`, `npx hardhat test`).
4. **Control de upgrades**: `_authorizeUpgrade` restringido a `DEFAULT_ADMIN_ROLE`.
5. **Credit score y configuración**: `setCreditScore` requiere `CREDIT_SCORE_SETTER_ROLE`; `setCreditScoreWeight` y `setThreshold` requieren `DEFAULT_ADMIN_ROLE`. El deployer recibe ambos roles en `initialize`.

## Comandos útiles

```bash
npm test                    # Ejecutar tests (mocha)
npx hardhat test            # Idem vía Hardhat
npx hardhat compile         # Compilar contratos
npx hardhat accounts        # Listar cuentas (task local)
```

---

*Este documento describe el estado del proyecto para facilitar el análisis y las sugerencias de código; conviene actualizarlo cuando se implementen los contratos vacíos o se cambie la CI.*
