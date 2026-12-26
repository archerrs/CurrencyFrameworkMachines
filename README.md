# CurrencyFrameworkMachines

A UE4SS Lua add-on for **Cash Cleaner Simulator** that makes the older money counters understand the banknotes added by the **Currency Framework**.

> **Status: beta (0.1.0).** It loads without errors and installs its hooks on all three machine classes. Long-term use of every machine with every denomination has not been fully tested yet. See [Test status](#test-status).

## What it does

The Currency Framework adds new banknotes to the game's own currencies (for example USD 2 / USD 5 and EUR 5 / EUR 10 / EUR 200). It already extends the Tier 3 money counter and the coin sorter, but the older machines still only knew the original notes, so the new ones could not be selected or counted separately.

This mod extends:

| Machine | Class |
|---|---|
| Tier 1 money counter | `BP_MoneyCounter` |
| Tier 2 money counter (USD) | `BP_MoneyCounterTier2` |
| Tier 2 money counter (EUR) | `BP_MoneyCounterTier2_Euro` |
| Tier 2 Yen / Pounds | only when a pack adds notes to JPY / GBP |

The denomination button now cycles through the full list, highest first, ending on "all". With the default Currency Framework data:

- **USD:** 100 → 50 → 20 → 10 → 5 → 2 → all
- **EUR:** 200 → 100 → 50 → 20 → 10 → 5 → all

The counting filter and the number shown on the machine screen follow the same cycle.

The Marked Counter does not need this mod: it filters by mark type, not by denomination.

## How it works

- It reads the denomination lists from the Currency Framework's own pack files (`Mods/CurrencyFramework/Projects/<id>/CurrencyPacks/Native*/currency.lua`), so notes added there are picked up automatically.
- It only hooks the machine functions of the classes above, and only when the framework data has **more** denominations than the stock machine knows. A plain install without extra notes changes nothing.
- It does not modify any file of the game, of the Currency Framework, or of any other mod.

## Requirements

- Cash Cleaner Simulator (Steam), Windows
- [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) 3.0.1 (Lua build) with UEHelpers. Tested with 3.0.1-940.
- The **Currency Framework**, with a project that adds notes to the native currencies. Without it this mod does nothing.

## Installation

1. Download the latest zip from the Releases page (or from Nexus Mods).
2. Extract it into the game folder, the one that contains `CashCleanerSimulator`.
3. You should end up with:
   ```
   CashCleanerSimulator/Binaries/Win64/ue4ss/Mods/CurrencyFrameworkMachines/enabled.txt
   CashCleanerSimulator/Binaries/Win64/ue4ss/Mods/CurrencyFrameworkMachines/Scripts/main.lua
   ```
4. Start the game. `UE4SS.log` should contain lines like:
   ```
   [CFMachinesExt] BP_MoneyCounter: USD cycle 2,5,10,20,50,100,all  hooks=...
   [CFMachinesExt] ready: 3 machine class(es) extended
   ```

To install from the source, copy the `CurrencyFrameworkMachines` folder into `CashCleanerSimulator/Binaries/Win64/ue4ss/Mods/`.

## Uninstall

Delete the `CurrencyFrameworkMachines` folder. Nothing else was changed.

## Known notes

- A machine saved with the stock denomination setting may show a different value the first time (the stock cycle was shorter). Press the button once to re-select.
- It hooks the same machine functions as any mod that changes the money counters' denomination filter, so two such mods can conflict.
- Yen and Pounds machines are only extended if a pack adds notes to those currencies.

## Test status

- **Verified in game:** the mod loads without errors and installs its hooks on the three machine classes.
- **Not yet fully tested:** every machine type with every denomination over a long session. If something counts wrongly, please open an issue and attach your `UE4SS.log` (lines starting with `[CFMachinesExt]`).

## Credits

- **Currency Framework**: this mod builds on it and follows its hook style. Small helper routines (keeping reflected objects alive, a deferred-task queue) mirror the approach used there. Please check that mod's own terms.
- UE4SS contributors.
- Written with AI assistance (Claude, by Anthropic).

## License

See [LICENSE](LICENSE).
