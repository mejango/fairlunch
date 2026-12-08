// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IJBBuybackHookRegistry} from "@bananapus/buyback-hook-v6/src/interfaces/IJBBuybackHookRegistry.sol";
import {IJBController} from "@bananapus/core-v6/src/interfaces/IJBController.sol";
import {IJBDirectory} from "@bananapus/core-v6/src/interfaces/IJBDirectory.sol";
import {IJBMultiTerminal} from "@bananapus/core-v6/src/interfaces/IJBMultiTerminal.sol";
import {IJBTerminal} from "@bananapus/core-v6/src/interfaces/IJBTerminal.sol";
import {IJBTokens} from "@bananapus/core-v6/src/interfaces/IJBTokens.sol";
import {IJBOmnichainDeployer} from "@bananapus/omnichain-deployers-v6/src/interfaces/IJBOmnichainDeployer.sol";
import {IJBSucker} from "@bananapus/suckers-v6/src/interfaces/IJBSucker.sol";
import {IJBSuckerRegistry} from "@bananapus/suckers-v6/src/interfaces/IJBSuckerRegistry.sol";
import {IGeomeanOracle} from "@bananapus/univ4-router-v6/src/interfaces/IGeomeanOracle.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {IPositionManager} from "@uniswap/v4-periphery/src/interfaces/IPositionManager.sol";

import {IFairLunchClaims} from "./IFairLunchClaims.sol";
import {IFairLunchDataHook} from "./IFairLunchDataHook.sol";
import {IFairLunchPool} from "./IFairLunchPool.sol";
import {FairLunchConfig} from "../structs/FairLunchConfig.sol";
import {FairLunchRecord} from "../structs/FairLunchRecord.sol";

/// @notice A token launcher. A lunch raises ETH or an ERC-20 at a fixed price until a deadline, is then served into a
/// locked Uniswap V4 pool by anyone, and from then on turns every payment it receives into a buyback and burn.
interface IFairLunch {
    /// @notice Emitted when a lunch's balance is used to buy its token from the pool and burn it.
    /// @param projectId The ID of the lunch's project.
    /// @param spent The amount of the lunch's money spent buying tokens.
    /// @param burned The number of tokens burned.
    /// @param caller The address that called the function.
    event Burn(uint256 indexed projectId, uint256 spent, uint256 burned, address caller);

    /// @notice Emitted when a lunch's liquidity fees are collected.
    /// @param projectId The ID of the lunch's project.
    /// @param tokensBurned The number of tokens collected and burned.
    /// @param paid The amount of the lunch's money collected.
    /// @param caller The address that called the function.
    event Collect(uint256 indexed projectId, uint256 tokensBurned, uint256 paid, address caller);

    /// @notice Emitted when a lunch is created on this chain.
    /// @param projectId The ID of the lunch's project on this chain.
    /// @param hostChainId The ID of the chain the lunch takes place on.
    /// @param creator The address that receives the kept money, the JBP6 minted by fees, and the vested tokens.
    /// @param deadline The timestamp after which the fundraise stops and the lunch can be served.
    /// @param caller The address that called the function.
    event Create(
        uint256 indexed projectId,
        uint256 indexed hostChainId,
        address indexed creator,
        uint256 deadline,
        address caller
    );

    /// @notice Emitted when a pool fee cut that the fee project could not take is held for later retry.
    /// @param feeProjectId The ID of the fee project.
    /// @param token The token the fee is held in.
    /// @param beneficiary The address that receives the fee project's tokens on retry.
    /// @param amount The amount held.
    /// @param caller The address that called `collect`.
    event HoldFee(
        uint256 indexed feeProjectId, address indexed token, address indexed beneficiary, uint256 amount, address caller
    );

    /// @notice Emitted when a held pool fee cut is retried and paid to its fee project.
    /// @param feeProjectId The ID of the fee project.
    /// @param token The token the fee was held in.
    /// @param beneficiary The address that received the fee project's tokens.
    /// @param amount The amount paid.
    /// @param caller The address that retried the fee.
    event ProcessHeldFee(
        uint256 indexed feeProjectId, address indexed token, address indexed beneficiary, uint256 amount, address caller
    );

    /// @notice Emitted when a chain's revenue is sent to the lunch's host chain.
    /// @param projectId The ID of the lunch's project on this chain.
    /// @param sucker The sucker the revenue was sent through.
    /// @param tokenCount The number of tokens minted to carry the revenue.
    /// @param caller The address that called the function.
    event SendHome(uint256 indexed projectId, address sucker, uint256 tokenCount, address caller);

    /// @notice Emitted when a lunch is served.
    /// @param projectId The ID of the lunch's project.
    /// @param raised The amount of money the fundraise ended with.
    /// @param poolAmount The amount of money available to the pool once the creator's keep and the JB fee were paid.
    /// @param poolTokens The number of tokens minted for the pool's other side.
    /// @param creatorTokens The number of tokens minted for the creator, vesting in `CLAIMS`.
    /// @param positionId The ID of the Uniswap V4 liquidity position.
    /// @param caller The address that called the function.
    event Serve(
        uint256 indexed projectId,
        uint256 raised,
        uint256 poolAmount,
        uint256 poolTokens,
        uint256 creatorTokens,
        uint256 positionId,
        address caller
    );

    /// @notice Emitted when the project that shares pool fees with JBP6 is set.
    /// @param projectId The ID of the project.
    /// @param caller The address that called the function.
    event SetSplitProjectId(uint256 indexed projectId, address caller);

    /// @notice Emitted when a lunch's creator updates `minGas` on an already-mapped sucker token pair.
    /// @param projectId The ID of the lunch's project.
    /// @param sucker The sucker whose mapping was updated.
    /// @param localToken The mapped local token address.
    /// @param remoteToken The mapped remote token address.
    /// @param minGas The new minimum gas value.
    /// @param caller The address that called the function.
    event UpdateSuckerMinGas(
        uint256 indexed projectId,
        IJBSucker indexed sucker,
        address localToken,
        bytes32 remoteToken,
        uint32 minGas,
        address caller
    );

    /// @notice The registry of the buyback hook that routes a served lunch's payments and cash outs through its pool.
    function BUYBACK_REGISTRY() external view returns (IJBBuybackHookRegistry);

    /// @notice The holder of the tokens each lunch gives to a list of addresses.
    function CLAIMS() external view returns (IFairLunchClaims);

    /// @notice The controller every lunch is launched with.
    function CONTROLLER() external view returns (IJBController);

    /// @notice The data hook of every lunch, which holds the rules for its payments and cash outs.
    function DATA_HOOK() external view returns (IFairLunchDataHook);

    /// @notice The directory of terminals and controllers.
    function DIRECTORY() external view returns (IJBDirectory);

    /// @notice The most of the token supply the creator and the claims can get together, out of
    /// `JBConstants.SPLITS_TOTAL_PERCENT`.
    function MAX_GRANTED_PERCENT() external view returns (uint256);

    /// @notice The highest `minGas` a lunch's sucker mapping may carry, keeping `sendHome` below bridge gas limits.
    function MAX_SUCKER_MIN_GAS() external view returns (uint32);

    /// @notice The deployer every lunch is launched through, which wires up its suckers.
    function OMNICHAIN_DEPLOYER() external view returns (IJBOmnichainDeployer);

    /// @notice The holder of every lunch's liquidity, which trades in its pool.
    function POOL() external view returns (IFairLunchPool);

    /// @notice The fee of every lunch's pool, in hundredths of a basis point (1%).
    function POOL_FEE() external view returns (uint24);

    /// @notice The terminal that takes payments in other tokens and swaps them into a lunch's money.
    function ROUTER_TERMINAL_REGISTRY() external view returns (IJBTerminal);

    /// @notice The registry of every lunch's suckers.
    function SUCKER_REGISTRY() external view returns (IJBSuckerRegistry);

    /// @notice The terminal every lunch holds its money in.
    function TERMINAL() external view returns (IJBMultiTerminal);

    /// @notice The tick spacing of every lunch's pool.
    function TICK_SPACING() external view returns (int24);

    /// @notice The token ledger.
    function TOKENS() external view returns (IJBTokens);

    /// @notice The number of tokens a payer receives per whole unit of the lunch's money during the fundraise, and the
    /// price the pool opens at.
    function TOKENS_PER_UNIT() external view returns (uint256);

    /// @notice The farthest a burn's buy can push the price past its time-weighted average, in ticks.
    function TWAP_MAX_DEVIATION() external view returns (int24);

    /// @notice The number of seconds of price history a burn's buy is bounded by, and the wait after serving before
    /// the first one.
    function TWAP_WINDOW() external view returns (uint32);

    /// @notice Pool fees a fee project could not take at `collect` time, held until `processHeldFeeOf` succeeds.
    /// @param feeProjectId The ID of the fee project.
    /// @param token The token the fee is held in.
    /// @param beneficiary The address that receives the fee project's tokens on retry.
    /// @return amount The amount held.
    function heldFeeOf(uint256 feeProjectId, address token, address beneficiary) external view returns (uint256 amount);

    /// @notice The Uniswap V4 hook every lunch's pool uses, which records the price history buybacks are bounded by.
    function oracleHook() external view returns (IGeomeanOracle);

    /// @notice The Uniswap V4 pool of a lunch.
    /// @param projectId The ID of the lunch's project.
    /// @return key The pool's key.
    function poolKeyOf(uint256 projectId) external view returns (PoolKey memory key);

    /// @notice What Fair Lunch remembers about a lunch.
    /// @param projectId The ID of the lunch's project.
    /// @return record The lunch's record.
    function recordOf(uint256 projectId) external view returns (FairLunchRecord memory record);

    /// @notice When a lunch was served.
    /// @param projectId The ID of the lunch's project.
    /// @return servedAt The timestamp the lunch was served at, or zero if it hasn't been, or is served elsewhere.
    function servedAtOf(uint256 projectId) external view returns (uint256 servedAt);

    /// @notice The ID of the project that gets half of the money side of every lunch's pool fees on this chain. Zero
    /// until JBP6's operator sets it.
    function splitProjectId() external view returns (uint256);

    /// @notice Use a served lunch's whole balance to buy its token from the pool and burn it.
    /// @param projectId The ID of the lunch's project.
    /// @return spent The amount of the lunch's money spent buying tokens.
    /// @return burned The number of tokens burned.
    function burn(uint256 projectId) external returns (uint256 spent, uint256 burned);

    /// @notice Collect a served lunch's liquidity fees, burning the token side and paying the money side into JBP6 with
    /// the creator as beneficiary. Once `splitProjectId` is set, half of the money side is paid into that project the
    /// same way.
    /// @param projectId The ID of the lunch's project.
    /// @return tokensBurned The number of tokens collected and burned.
    /// @return paid The amount of the lunch's money collected.
    function collect(uint256 projectId) external returns (uint256 tokensBurned, uint256 paid);

    /// @notice Make a lunch on this chain.
    /// @param config The lunch's configuration.
    /// @return projectId The ID of the lunch's project on this chain.
    function createFor(FairLunchConfig calldata config) external payable returns (uint256 projectId);

    /// @notice Retry paying a held pool fee to its fee project. Reverts if the fee project still cannot take it.
    /// @param feeProjectId The ID of the fee project.
    /// @param token The token the fee is held in.
    /// @param beneficiary The address that receives the fee project's tokens.
    function processHeldFeeOf(uint256 feeProjectId, address token, address beneficiary) external;

    /// @notice Send this chain's revenue to the lunch's host chain.
    /// @param projectId The ID of the lunch's project on this chain.
    /// @param messagingGasLimit The destination gas limit the sucker requests from the bridge.
    function sendHome(uint256 projectId, uint256 messagingGasLimit) external payable;

    /// @notice Serve a lunch once its deadline has passed.
    /// @param projectId The ID of the lunch's project.
    function serve(uint256 projectId) external;

    /// @notice One-shot setter for this chain's Uniswap V4 addresses.
    /// @param newPositionManager The Uniswap V4 position manager.
    /// @param newOracleHook The Uniswap V4 hook every lunch's pool uses.
    function setChainSpecificConstants(IPositionManager newPositionManager, IGeomeanOracle newOracleHook) external;

    /// @notice One-shot setter for the project that shares pool fees with JBP6 on this chain. Only JBP6's operator.
    /// @param projectId The ID of the project to pay half of the money side of pool fees into.
    function setSplitProjectId(uint256 projectId) external;

    /// @notice Update the `minGas` of an already-mapped token pair on one of a lunch's suckers. Only the creator.
    /// @param projectId The ID of the lunch's project.
    /// @param sucker The sucker whose mapping should be updated.
    /// @param localToken The already-mapped local token address.
    /// @param remoteToken The already-mapped remote token address.
    /// @param minGas The new minimum gas value for the mapping.
    function updateSuckerMinGas(
        uint256 projectId,
        IJBSucker sucker,
        address localToken,
        bytes32 remoteToken,
        uint32 minGas
    )
        external;
}
