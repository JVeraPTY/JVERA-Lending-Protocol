// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;

import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import {AccessControlUpgradeable} from "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {IJVERA} from "./interfaces/IJVERA.sol";

/**
 * @title JVERA Lending Contract
 * @author c-n-o-t-e
 * @notice .......
 * @dev ....
 */

contract JVERALending is
    Initializable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable,
    AccessControlUpgradeable
{
    using SafeERC20 for IJVERA;
    using SafeERC20 for IERC20;

    error JVERALending_AlreadyBorrowed();
    error JVERALending_Invalid_Base_Asset();
    error JVERALending_Asset_Not_Supported();
    error JVERALending_No_Pending_Repayment();
    error JVERALending_Amount_Cannot_Be_Zero();
    error JVERALending_Amount_Above_Total_Owed();
    error JVERALending_Amount_Not_Exact_Amount_Due();
    error JVERALending_Cannot_Pay_Less_Than_Monthly_Due();
    error JVERALending_Amount_Not_Equal_to_Months_Loan_Cost();
    error JVERALending_Loan_Length_Not_Within_Approved_Range();
    error JVERALending_Amount_Above_User_Available_Collateral();
    error JVERALending_CreditScoreWeight_Sum_Should_Be_One();
    error JVERALending_Not_Enough_Credit_Score();
    error JVERALending_Active_Loan_Cannot_Withdraw();
    error JVERALending_Insufficient_Free_Collateral();
    error JVERALending_Invalid_Collateral_Asset();
    error JVERALending_Amount_Must_Be_GT_Zero();

    event Supply(
        address indexed supplier,
        address indexed asset,
        uint256 amount
    );

    event Borrow(address indexed borrower, uint256 amount);
    event WithdrawCollateral(
        address indexed supplier,
        address indexed asset,
        uint256 amount
    );

    bytes32 public constant CREDIT_SCORE_SETTER_ROLE =
        keccak256("CREDIT_SCORE_SETTER_ROLE");

    IJVERA public BASE_ASSET;
    uint256 public constant GRACE_PERIOD = 72 hours;
    uint256 public constant MIN_LOAN_MONTH_LENGTH = 3;
    uint256 public constant MAX_LOAN_MONTH_LENGTH = 12;
    uint256 public constant MONTHLY_INTEREST_RATE = 500; //5%

    // Credit Score Weight (public for getters)
    uint256 public initialCreditScoreW1;
    uint256 public guarantorScoreW2;
    uint256 public paymentHistoryW3;
    uint256 public loanUtilizationRateW4;
    uint256 public kycW5;

    uint256 public threshold;

    // keccak256(abi.encode(uint256(keccak256("jvera.storage.JVERALending")) - 1)) & ~bytes32(uint256(0xff))
    bytes32 private constant JVERALendingStorageLocation =
        keccak256(abi.encode(uint256(keccak256("jvera.storage.JVERALending")) - 1)) & ~bytes32(uint256(0xff));

    struct JVERALendingStorage {
        uint256 totalBaseAssetBorrowed;
        mapping(address borrower => uint256) loanLength;
        mapping(address supportedTokens => bool) assets;
        // credit score params
        mapping(address borrower => uint256) initialCreditScore;
        mapping(address borrower => uint256) guarantorScore;
        mapping(address borrower => uint256) kyc;
        mapping(address borrower => uint256) totalTimelyRepayments;
        mapping(address borrower => uint256) totalRepayment;
        mapping(address borrower => uint256) totalLoanAmountTaken;
        mapping(address borrower => uint256) monthsMissed;
        mapping(address borrower => uint256) monthsRepaid;
        mapping(address borrower => uint256) penaltyPoint;
        mapping(address borrower => uint256) nextPaymentDue;
        mapping(address borrower => uint256) lockUpDuration;
        mapping(address borrower => uint256) amountRemaining;
        mapping(address supplier => address) collateralAsset;
        mapping(address borrower => uint256) borrowedTimestamp;
        mapping(address supplier => uint256) suppliedCollateral;
        mapping(address borrower => uint256) borrowedCollateral;
        mapping(address borrower => uint256) penaltyPointTimestamp;
        mapping(address supportedTokens => uint256) totalSuppliedAssets;
    }

    function _getJVERALendingStorage()
        private
        pure
        returns (JVERALendingStorage storage $)
    {
        bytes32 slot = JVERALendingStorageLocation;
        // slither-disable-next-line assembly
        assembly {
            $.slot := slot
        }
    }

    function initialize(
        IJVERA token,
        address[] calldata supplyAssets
    ) public initializer {
        BASE_ASSET = token;

        __Pausable_init();
        __ReentrancyGuard_init();
        __AccessControl_init();
        __UUPSUpgradeable_init();

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(CREDIT_SCORE_SETTER_ROLE, msg.sender);

        JVERALendingStorage storage $ = _getJVERALendingStorage();

        for (uint i; i < supplyAssets.length; i++) {
            $.assets[supplyAssets[i]] = true;
        }

        initialCreditScoreW1 = 30;
        guarantorScoreW2 = 20;
        paymentHistoryW3 = 20;
        loanUtilizationRateW4 = 15;
        kycW5 = 15;

        threshold = 1000;
    }

    function _authorizeUpgrade(address) internal override onlyRole(DEFAULT_ADMIN_ROLE) {}

    function supply(address asset, uint256 amount) external whenNotPaused nonReentrant {
        JVERALendingStorage storage $ = _getJVERALendingStorage();
        if (!$.assets[asset]) revert JVERALending_Asset_Not_Supported();

        IERC20(asset).safeTransferFrom(msg.sender, address(this), amount);
        $.suppliedCollateral[msg.sender] += amount;

        $.collateralAsset[msg.sender] = asset;
        $.totalSuppliedAssets[asset] += amount;

        emit Supply(msg.sender, asset, amount);
    }

    // the model we're working with is you offer collateral you can only make one borrow, u must repay that before borrowing again.

    function borrow(uint256 amount, uint256 loanLength) external whenNotPaused nonReentrant {
        if (amount == 0) revert JVERALending_Amount_Cannot_Be_Zero();
        JVERALendingStorage storage $ = _getJVERALendingStorage();

        if (
            loanLength > MAX_LOAN_MONTH_LENGTH ||
            loanLength < MIN_LOAN_MONTH_LENGTH
        ) revert JVERALending_Loan_Length_Not_Within_Approved_Range();

        uint256 lockUpDuration = 30 days * loanLength;

        if ($.borrowedCollateral[msg.sender] > 0)
            revert JVERALending_AlreadyBorrowed();

        // $.creditScore will be used to determine undercollaterized loans given to user
        uint256 paymentHistory = 0;
        if (
            $.totalRepayment[msg.sender] != 0 &&
            $.totalTimelyRepayments[msg.sender] != 0
        )
            paymentHistory =
                ($.totalTimelyRepayments[msg.sender] /
                    $.totalRepayment[msg.sender]) *
                100;
        uint256 loanUtilizationRate = ($.totalLoanAmountTaken[msg.sender] /
            $.suppliedCollateral[msg.sender]) * 100;
        uint256 creditScore = (initialCreditScoreW1 *
            $.initialCreditScore[msg.sender] +
            guarantorScoreW2 *
            $.guarantorScore[msg.sender] +
            paymentHistoryW3 *
            paymentHistory +
            loanUtilizationRate *
            loanUtilizationRateW4 +
            $.kyc[msg.sender] *
            kycW5) / 100;
        if (creditScore < threshold)
            revert JVERALending_Not_Enough_Credit_Score();

        if ($.suppliedCollateral[msg.sender] < amount)
            revert JVERALending_Amount_Above_User_Available_Collateral();

        $.nextPaymentDue[msg.sender] = block.timestamp + 30 days;
        $.borrowedTimestamp[msg.sender] = block.timestamp;
        $.lockUpDuration[msg.sender] = lockUpDuration;
        $.borrowedCollateral[msg.sender] = amount;
        $.amountRemaining[msg.sender] = amount;

        // to be handle by the treasury
        BASE_ASSET.mint(amount, msg.sender);
        $.totalBaseAssetBorrowed += amount;

        $.totalLoanAmountTaken[msg.sender] += amount;

        emit Borrow(msg.sender, amount);
    }

    function repayOutstandingLoans() external nonReentrant {
        JVERALendingStorage storage $ = _getJVERALendingStorage();
        if ($.borrowedCollateral[msg.sender] == 0)
            revert JVERALending_No_Pending_Repayment();

        uint256 loanDuration = $.lockUpDuration[msg.sender] / 30 days;
        uint256 monthlyPayment = calculateRepaymentPerMonth(
            $.borrowedCollateral[msg.sender],
            loanDuration
        );
        uint256 monthsLeft = loanDuration - $.monthsRepaid[msg.sender];
        uint256 totalOwed = monthlyPayment * monthsLeft;

        IERC20(address(BASE_ASSET)).safeTransferFrom(
            msg.sender,
            address(this),
            totalOwed
        );

        $.monthsRepaid[msg.sender] = loanDuration;
        $.amountRemaining[msg.sender] = 0;
        $.totalRepayment[msg.sender] += totalOwed;
    }

    function repayLoan(
        uint256 amount
    ) external nonReentrant returns (uint256 monthsCovered, uint256 remainingAmount) {
        JVERALendingStorage storage $ = _getJVERALendingStorage();
        if (0 == $.borrowedCollateral[msg.sender])
            revert JVERALending_No_Pending_Repayment();

        uint256 loanDuration = $.lockUpDuration[msg.sender] / 30 days;

        uint monthlyPaymentDue = calculateRepaymentPerMonth(
            $.borrowedCollateral[msg.sender],
            loanDuration
        ); // principal might change

        if (amount < monthlyPaymentDue)
            revert JVERALending_Cannot_Pay_Less_Than_Monthly_Due();

        if (amount == monthlyPaymentDue) {
            IERC20(address(BASE_ASSET)).safeTransferFrom(
                msg.sender,
                address(this),
                amount
            );

            monthsCovered = 1;
        } else if (amount > monthlyPaymentDue) {
            for (uint256 i = 2; i < loanDuration; i++) {
                uint256 a = monthlyPaymentDue * i;

                if (amount < a)
                    revert JVERALending_Amount_Not_Exact_Amount_Due();
                else if (amount > monthlyPaymentDue * loanDuration)
                    revert JVERALending_Amount_Above_Total_Owed();
                else if (amount == a) {
                    IERC20(address(BASE_ASSET)).safeTransferFrom(
                        msg.sender,
                        address(this),
                        amount
                    );

                    monthsCovered = i;
                    break;
                }
            }
        }

        uint256 nextPaymentDue = $.nextPaymentDue[msg.sender];
        uint256 penaltyTimestamp = $.penaltyPointTimestamp[msg.sender];
        uint256 missedMonths = getMonthsMissed();

        if (missedMonths > 0) {
            if ($.penaltyPoint[msg.sender] > 0) {
                if (block.timestamp > penaltyTimestamp + 30 days) {
                    uint256 elapsedTimeInSeconds = block.timestamp -
                        penaltyTimestamp;
                    uint256 additionalMonthsPassed = elapsedTimeInSeconds /
                        30 days;

                    $.penaltyPoint[msg.sender] += additionalMonthsPassed;
                    $.penaltyPointTimestamp[msg.sender] =
                        penaltyTimestamp +
                        (30 days * additionalMonthsPassed);
                }
            } else {
                $.penaltyPoint[msg.sender] += missedMonths;
                $.penaltyPointTimestamp[msg.sender] =
                    nextPaymentDue +
                    (30 days * missedMonths);
            }
        } else {
            // Credit Score payment history
            $.totalTimelyRepayments[msg.sender] += amount;
        }

        // Credit Score payment history
        $.totalRepayment[msg.sender] += amount;

        if (block.timestamp > nextPaymentDue)
            $.nextPaymentDue[msg.sender] =
                nextPaymentDue +
                (30 days * monthsCovered);

        $.monthsRepaid[msg.sender] += monthsCovered;

        remainingAmount =
            $.borrowedCollateral[msg.sender] -
            $.monthsRepaid[msg.sender];

        $.amountRemaining[msg.sender] = remainingAmount;
    }

    function getMonthsMissed() internal view returns (uint256 monthsPassed) {
        JVERALendingStorage storage $ = _getJVERALendingStorage();
        uint256 lastpaymentDue = $.nextPaymentDue[msg.sender];

        // Check if payment is currently overdue
        if (block.timestamp > lastpaymentDue + GRACE_PERIOD) {
            monthsPassed++;

            for (uint256 i = 1; i < MAX_LOAN_MONTH_LENGTH + 1; i++) {
                if (
                    block.timestamp >
                    lastpaymentDue + (30 days * i) + GRACE_PERIOD
                ) monthsPassed++;
                else break;
            }
        }

        return monthsPassed;
    }

    // calculation needs to be refined down the road.
    function suppliedCollateral(address user) external view returns (uint256) {
        return _getJVERALendingStorage().suppliedCollateral[user];
    }

    function borrowedCollateral(address user) external view returns (uint256) {
        return _getJVERALendingStorage().borrowedCollateral[user];
    }

    function amountRemaining(address user) external view returns (uint256) {
        return _getJVERALendingStorage().amountRemaining[user];
    }

    function initialCreditScore(address user) external view returns (uint256) {
        return _getJVERALendingStorage().initialCreditScore[user];
    }

    function guarantorScore(address user) external view returns (uint256) {
        return _getJVERALendingStorage().guarantorScore[user];
    }

    function kyc(address user) external view returns (uint256) {
        return _getJVERALendingStorage().kyc[user];
    }

    function totalSuppliedAssets(address asset) external view returns (uint256) {
        return _getJVERALendingStorage().totalSuppliedAssets[asset];
    }

    function collateralAsset(address user) external view returns (address) {
        return _getJVERALendingStorage().collateralAsset[user];
    }

    function calculateRepaymentPerMonth(
        uint256 principal,
        uint256 termInMonths
    ) public pure returns (uint256 monthlyRepayment) {
        uint256 initialNumerator = (1 + MONTHLY_INTEREST_RATE) ** termInMonths;
        uint256 numerator = initialNumerator / 100;
        uint denominator = initialNumerator - 100 ** termInMonths;

        monthlyRepayment = (principal * numerator) / denominator;
    }

    function getCollateralNeededForLoan(
        uint256 amount,
        uint256 loanLength
    ) public pure returns (uint256 collateral) {
        if (
            loanLength > MAX_LOAN_MONTH_LENGTH ||
            loanLength < MIN_LOAN_MONTH_LENGTH
        ) return 0;
        return amount;
    }

    function withdrawCollateral(
        address asset,
        uint256 amount
    ) external whenNotPaused nonReentrant {
        if (amount == 0) revert JVERALending_Amount_Must_Be_GT_Zero();
        JVERALendingStorage storage $ = _getJVERALendingStorage();

        if ($.collateralAsset[msg.sender] != asset)
            revert JVERALending_Invalid_Collateral_Asset();

        uint256 freeCollateral = $.borrowedCollateral[msg.sender] == 0
            ? $.suppliedCollateral[msg.sender]
            : $.suppliedCollateral[msg.sender] - $.amountRemaining[msg.sender];

        if (amount > freeCollateral)
            revert JVERALending_Insufficient_Free_Collateral();

        $.suppliedCollateral[msg.sender] -= amount;
        $.totalSuppliedAssets[asset] -= amount;

        if ($.suppliedCollateral[msg.sender] == 0) {
            $.collateralAsset[msg.sender] = address(0);
        }

        IERC20(asset).safeTransfer(msg.sender, amount);
        emit WithdrawCollateral(msg.sender, asset, amount);
    }

    function setCreditScoreWeight(
        uint256 w1,
        uint256 w2,
        uint256 w3,
        uint256 w4,
        uint256 w5
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        if (w1 + w2 + w3 + w4 + w5 != 100)
            revert JVERALending_CreditScoreWeight_Sum_Should_Be_One();
        initialCreditScoreW1 = w1;
        guarantorScoreW2 = w2;
        paymentHistoryW3 = w3;
        loanUtilizationRateW4 = w4;
        kycW5 = w5;
    }

    function setThreshold(uint256 _threshold) external onlyRole(DEFAULT_ADMIN_ROLE) {
        threshold = _threshold;
    }

    function setCreditScore(
        uint256 _initialCreditScore,
        uint256 _guarantorScore,
        uint256 _kyc
    ) external onlyRole(CREDIT_SCORE_SETTER_ROLE) {
        JVERALendingStorage storage $ = _getJVERALendingStorage();

        $.initialCreditScore[msg.sender] = _initialCreditScore;
        $.guarantorScore[msg.sender] = _guarantorScore;
        $.kyc[msg.sender] = _kyc;
    }
}
