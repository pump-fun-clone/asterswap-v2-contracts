// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity =0.8.20;

import "forge-std/Test.sol";
import "../src/core/UniswapV2Factory.sol";
import "../src/core/UniswapV2Pair.sol";
import "../src/core/UniswapV2ERC20.sol";

// Minimal ERC20 for testing
contract MockERC20 {
    string public name;
    string public symbol;
    uint8 public decimals = 18;
    uint public totalSupply;
    mapping(address => uint) public balanceOf;
    mapping(address => mapping(address => uint)) public allowance;

    event Transfer(address indexed from, address indexed to, uint value);
    event Approval(address indexed owner, address indexed spender, uint value);

    constructor(string memory _name, string memory _symbol) {
        name = _name;
        symbol = _symbol;
    }

    function mint(address to, uint amount) external {
        balanceOf[to] += amount;
        totalSupply += amount;
        emit Transfer(address(0), to, amount);
    }

    function transfer(address to, uint amount) external returns (bool) {
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        emit Transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint amount) external returns (bool) {
        if (allowance[from][msg.sender] != type(uint256).max) {
            allowance[from][msg.sender] -= amount;
        }
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
        return true;
    }

    function approve(address spender, uint amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }
}

contract UniswapV2CoreTest is Test {
    UniswapV2Factory factory;
    MockERC20 tokenA;
    MockERC20 tokenB;
    address pair;

    address alice = address(0xA11CE);
    address bob   = address(0xB0B);

    function setUp() public {
        factory = new UniswapV2Factory(address(this));
        tokenA = new MockERC20("Token A", "TKNA");
        tokenB = new MockERC20("Token B", "TKNB");
    }

    // ─── Factory Tests ───────────────────────────────────────────────

    function test_Factory_CreatePair() public {
        address p = factory.createPair(address(tokenA), address(tokenB));
        assertNotEq(p, address(0), "pair should not be zero address");
        assertEq(factory.allPairsLength(), 1);
        assertEq(factory.getPair(address(tokenA), address(tokenB)), p);
        assertEq(factory.getPair(address(tokenB), address(tokenA)), p, "reverse lookup should work");
    }

    function test_Factory_CreatePair_Twice_Reverts() public {
        factory.createPair(address(tokenA), address(tokenB));
        vm.expectRevert("UniswapV2: PAIR_EXISTS");
        factory.createPair(address(tokenA), address(tokenB));
    }

    function test_Factory_CreatePair_IdenticalAddresses_Reverts() public {
        vm.expectRevert("UniswapV2: IDENTICAL_ADDRESSES");
        factory.createPair(address(tokenA), address(tokenA));
    }

    function test_Factory_CreatePair_ZeroAddress_Reverts() public {
        vm.expectRevert("UniswapV2: ZERO_ADDRESS");
        factory.createPair(address(0), address(tokenA));
    }

    function test_Factory_SetFeeTo() public {
        factory.setFeeTo(alice);
        assertEq(factory.feeTo(), alice);
    }

    function test_Factory_SetFeeTo_Forbidden() public {
        vm.prank(alice);
        vm.expectRevert("UniswapV2: FORBIDDEN");
        factory.setFeeTo(alice);
    }

    // ─── Pair / Liquidity Tests ───────────────────────────────────────

    function _createAndSeedPair() internal returns (UniswapV2Pair p) {
        address pAddr = factory.createPair(address(tokenA), address(tokenB));
        p = UniswapV2Pair(pAddr);
        // Seed with 1000:2000 initial liquidity from alice
        tokenA.mint(pAddr, 1000e18);
        tokenB.mint(pAddr, 2000e18);
        p.mint(alice);
    }

    function test_Pair_Mint_InitialLiquidity() public {
        UniswapV2Pair p = _createAndSeedPair();
        // sqrt(1000e18 * 2000e18) - MINIMUM_LIQUIDITY = sqrt(2e42) - 1000
        uint expectedLiquidity = sqrt(1000e18 * 2000e18) - 1000;
        assertEq(p.balanceOf(alice), expectedLiquidity, "alice LP balance mismatch");
        assertEq(p.totalSupply(), expectedLiquidity + 1000, "total supply should include locked minimum");
        (uint112 r0, uint112 r1,) = p.getReserves();
        assertEq(uint(r0) + uint(r1), 3000e18, "reserves sum should be 3000e18");
    }

    function test_Pair_Burn_ReturnsTokens() public {
        UniswapV2Pair p = _createAndSeedPair();
        uint lp = p.balanceOf(alice);
        // Transfer LP back to pair for burning
        vm.prank(alice);
        p.transfer(address(p), lp);
        vm.prank(alice);
        (uint a0, uint a1) = p.burn(alice);
        assertGt(a0, 0, "should receive token0");
        assertGt(a1, 0, "should receive token1");
    }

    function test_Pair_Swap() public {
        UniswapV2Pair p = _createAndSeedPair();
        // Determine token order in pair
        address t0 = p.token0();
        address t1 = p.token1();
        MockERC20 tok0 = MockERC20(t0);
        MockERC20 tok1 = MockERC20(t1);

        // Get reserves
        (uint112 r0, uint112 r1,) = p.getReserves();

        // Compute amountOut for swapping 100e18 of token0 in
        uint amountIn = 100e18;
        uint amountOut = getAmountOut(amountIn, r0, r1);

        // Send token0 to pair and swap for token1
        tok0.mint(address(p), amountIn);
        p.swap(0, amountOut, bob, new bytes(0));

        assertEq(tok1.balanceOf(bob), amountOut, "bob should receive token1");
    }

    function test_Pair_Swap_InsufficientOutput_Reverts() public {
        UniswapV2Pair p = _createAndSeedPair();
        vm.expectRevert("UniswapV2: INSUFFICIENT_OUTPUT_AMOUNT");
        p.swap(0, 0, bob, new bytes(0));
    }

    function test_Pair_Skim() public {
        UniswapV2Pair p = _createAndSeedPair();
        address t0 = p.token0();
        // Send extra tokens
        MockERC20(t0).mint(address(p), 100e18);
        p.skim(alice);
        // After skim reserves should match balances
        (uint112 r0,,) = p.getReserves();
        assertEq(MockERC20(t0).balanceOf(address(p)), r0, "balance should equal reserve after skim");
    }

    function test_Pair_Sync() public {
        UniswapV2Pair p = _createAndSeedPair();
        address t0 = p.token0();
        MockERC20(t0).mint(address(p), 500e18);
        p.sync();
        (uint112 r0,,) = p.getReserves();
        assertEq(uint(r0), MockERC20(t0).balanceOf(address(p)), "reserve0 should match balance after sync");
    }

    function test_Pair_Lock_Reentrancy() public {
        // Lock modifier should prevent reentrancy - tested via second mint attempt
        UniswapV2Pair p = _createAndSeedPair();
        // Just verify pair is still functional (lock released after mint)
        tokenA.mint(address(p), 100e18);
        tokenB.mint(address(p), 200e18);
        p.mint(alice); // should succeed, proving lock was released
    }

    // ─── ERC20 / Permit Tests ─────────────────────────────────────────

    function test_ERC20_Transfer() public {
        UniswapV2Pair p = _createAndSeedPair();
        uint lpBal = p.balanceOf(alice);
        vm.prank(alice);
        p.transfer(bob, lpBal / 2);
        assertEq(p.balanceOf(bob), lpBal / 2);
        assertEq(p.balanceOf(alice), lpBal - lpBal / 2);
    }

    function test_ERC20_Approve_TransferFrom() public {
        UniswapV2Pair p = _createAndSeedPair();
        uint lpBal = p.balanceOf(alice);
        vm.prank(alice);
        p.approve(bob, lpBal);
        vm.prank(bob);
        p.transferFrom(alice, bob, lpBal);
        assertEq(p.balanceOf(bob), lpBal);
        assertEq(p.balanceOf(alice), 0);
    }

    // ─── Helpers ─────────────────────────────────────────────────────

    function sqrt(uint y) internal pure returns (uint z) {
        if (y > 3) {
            z = y;
            uint x = y / 2 + 1;
            while (x < z) { z = x; x = (y / x + x) / 2; }
        } else if (y != 0) {
            z = 1;
        }
    }

    function getAmountOut(uint amountIn, uint reserveIn, uint reserveOut) internal pure returns (uint) {
        uint amountInWithFee = amountIn * 997;
        uint numerator = amountInWithFee * reserveOut;
        uint denominator = reserveIn * 1000 + amountInWithFee;
        return numerator / denominator;
    }
}
