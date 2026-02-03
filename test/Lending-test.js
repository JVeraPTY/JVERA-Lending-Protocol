const { expect } = require('chai')
// const { parseEther } = require('ethers/lib/utils')
const { ethers, upgrades } = require('hardhat')

describe('Lending Smart Contract', () => {
  let JVERALendingFactory, JVERAMockFactory
  let jveraLending, jveraToken
  let accounts

  before(async () => {
    await upgrades.silenceWarnings();

    JVERALendingFactory = await ethers.getContractFactory('JVERALending')
    JVERAMockFactory = await ethers.getContractFactory('JVERAMock')

    accounts = await ethers.getSigners()
  })

  beforeEach(async () => {
    jveraToken = await JVERAMockFactory.connect(accounts[0]).deploy("JVERA", "JVERA")
    await jveraToken.waitForDeployment()

    jveraLending = await upgrades.deployProxy(JVERALendingFactory, [jveraToken.target, [jveraToken.target]], { initializer: "initialize" })
    await jveraLending.waitForDeployment()

    await (await jveraToken.connect(accounts[0]).mint(1000, accounts[0].address)).wait()
    await (await jveraToken.connect(accounts[0]).approve(jveraLending.target, 1000)).wait()
  })

  it('Test JveraToken', async () => {
    await (await jveraToken.connect(accounts[0]).mint(100, accounts[0].address)).wait()
    expect(await jveraToken.balanceOf(accounts[0].address)).to.equal(1100n)
  })

  it("should initialize the contract correctly", async function () {
    // Check if the BASE_ASSET variable is set correctly
    expect(await jveraLending.BASE_ASSET()).to.equal(jveraToken.target);
  });

  // Supply
  it("should supply collateral", async function () {
    // Supply collateral
    const asset = jveraToken.target; // Replace with the desired asset address
    const amount = 100; // Replace with the desired amount
    await jveraLending.supply(asset, amount);

    // Assert the state changes
    expect(await jveraLending.suppliedCollateral(accounts[0].address)).to.equal(amount);
    expect(await jveraLending.totalSuppliedAssets(asset)).to.equal(amount);
  });

  // Borrow
  it("should revert if amount is zero", async function () {
    await expect(jveraLending.borrow(0, 6)).to.be.rejectedWith(
      "JVERALending_Amount_Cannot_Be_Zero"
    );
  });

  it("should revert if loan length is not within approved range", async function () {
    await expect(jveraLending.borrow(100, 15)).to.be.rejectedWith(
      "JVERALending_Loan_Length_Not_Within_Approved_Range"
    );
  });

  it("should revert if user has already borrowed", async function () {
    // Mocking the user as having already borrowed
    await jveraLending.supply(jveraToken.target, 100);
    await (await jveraLending.setCreditScore(4000, 100, 100)).wait();
    await (await jveraLending.borrow(100, 10)).wait();

    await expect(jveraLending.borrow(200, 6)).to.be.rejectedWith(
      "JVERALending_AlreadyBorrowed"
    );
  });

  it("should revert if amount is above user's available collateral", async function () {
    // Mocking the user's available collateral as 150
    await jveraLending.supply(jveraToken.target, 150);
    await (await jveraLending.setCreditScore(4000, 100, 100)).wait();

    await expect(jveraLending.borrow(200, 6)).to.be.rejectedWith(
      "JVERALending_Amount_Above_User_Available_Collateral"
    );
  });

  it("should update the contract state correctly when borrowing", async function () {
    // Mocking the user's available collateral as 300
    await jveraLending.supply(jveraToken.target, 300);
    await (await jveraLending.setCreditScore(4000, 100, 100)).wait();

    await expect(jveraLending.borrow(200, 6))
      .to.emit(jveraLending, "Borrow")
      .withArgs(accounts[0].address, 200);

    // Asserting the updated contract state
    expect(await jveraLending.borrowedCollateral(accounts[0].address)).to.equal(200);
    expect(await jveraLending.amountRemaining(accounts[0].address)).to.equal(200);
  });

  // Repay Loan
  it("should revert when there is no pending repayment", async function () {
    // Call the repayLoan function and expect it to revert
    await expect(jveraLending.repayLoan(100)).to.be.rejectedWith(
      "JVERALending_No_Pending_Repayment"
    );
  });

  it("should revert when the amount is greater than the monthly due", async function () {
    await jveraLending.supply(jveraToken.target, 100);
    await (await jveraLending.setCreditScore(4000, 100, 100)).wait();
    await (await jveraLending.borrow(100, 10)).wait();

    // Call the repayLoan function and expect it to revert
    await expect(jveraLending.repayLoan(0)).to.be.rejectedWith(
      "JVERALending_Cannot_Pay_Less_Than_Monthly_Due"
    );
  });

  it("should repay the loan correctly", async function () {
    await jveraLending.supply(jveraToken.target, 100);
    await (await jveraLending.setCreditScore(4000, 100, 100)).wait();
    await (await jveraLending.borrow(100, 10)).wait();

    // Call the repayLoan function
    await (await jveraLending.connect(accounts[0]).repayLoan(10)).wait();

    // Perform assertions to verify the expected behavior
    expect(await jveraLending.amountRemaining(accounts[0].address)).to.equal(100);
  });

  // Calculate Repayment Per Month
  it("should calculate repayment per month correctly", async function () {
    const principal = 1000;
    const termInMonths = 12;
    const expectedMonthlyRepayment = 10;

    const result = await jveraLending.calculateRepaymentPerMonth(
      principal,
      termInMonths
    );

    expect(result).to.equal(expectedMonthlyRepayment);
  });

  // Set Credit Score Weight
  it("should revert if the sum of parameters is not one", async function () {
    const w1 = 10;
    const w2 = 20;
    const w3 = 30;
    const w4 = 40;
    const w5 = 50;

    await expect(jveraLending.setCreditScoreWeight(w1, w2, w3, w4, w5)).to.be.rejectedWith(
      "JVERALending_CreditScoreWeight_Sum_Should_Be_One"
    );
  });

  it("should set credit score parameters correctly", async function () {
    const w1 = 30;
    const w2 = 20;
    const w3 = 20;
    const w4 = 15;
    const w5 = 15;

    await jveraLending.setCreditScoreWeight(w1, w2, w3, w4, w5);

    expect(await jveraLending.initialCreditScoreW1()).to.equal(w1);
    expect(await jveraLending.guarantorScoreW2()).to.equal(w2);
    expect(await jveraLending.paymentHistoryW3()).to.equal(w3);
    expect(await jveraLending.loanUtilizationRateW4()).to.equal(w4);
    expect(await jveraLending.kycW5()).to.equal(w5);
  });

  // Set Credit Score
  it("should set credit score correctly", async function () {
    const initialCreditScore = 80;
    const guarantorScore = 90;
    const kyc = 95;

    await jveraLending.connect(accounts[0]).setCreditScore(initialCreditScore, guarantorScore, kyc);

    expect(await jveraLending.initialCreditScore(accounts[0].address)).to.equal(initialCreditScore);
    expect(await jveraLending.guarantorScore(accounts[0].address)).to.equal(guarantorScore);
    expect(await jveraLending.kyc(accounts[0].address)).to.equal(kyc);
  });

  // Set Threshold
  it("should set Threshold correctly", async function () {
    const threshold = 1000;

    await jveraLending.setThreshold(threshold);

    expect(await jveraLending.threshold()).to.equal(threshold);
  });
})
