// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract JVERAMock is ERC20 {
    constructor(
        string memory _symbol,
        string memory _name
    ) ERC20(_symbol, _name) {
        // _mint(msg.sender, 1000000000000 * 10 ** 18);
    }

    function mint(uint256 amount, address minter) external {
        _mint(minter, amount);
    }
}
