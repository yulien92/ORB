# Changelog

All notable user-visible changes to the ORB Opening Range Box are documented in
this file.

## [1.2.0] - 2026-12-25

### Added

- **Global session presets & custom schedule:** `NY Cash (09:30–16:00)`,
  `London (08:00–16:30)`, `Tokyo (09:00–15:00)`, and `Custom` (`HH:MM–HH:MM` in
  5-minute steps) with `Preset default` automatic timezone matching and
  fail-closed validation when session close does not exceed the opening range
  window.
- **Configurable confirmation candle timeframe:** `1m`, `3m`, `5m` (default),
  or `15m` confirmation closes with generalized divisor alignment
  (`confirmSeconds % chartTimeframeSeconds == 0`).
- **ORB Regime Diagnostics (`Relative ORB Width` & `% Daily ATR`):**
  Out-of-sample rolling `N`-session average ORB width comparison inside the
  higher-timeframe context plus prior closed `Daily ATR(N)` (`ta.atr(N)[1]`),
  classifying sessions into `Compressed`, `Normal`, or `Extended`.
- **Breakout Quality & Secondary Setups:**
  - `O(1)` 1440-slot out-of-sample `Time-of-Day RVOL` ring buffer on closed
    confirmation bars (`volume[1]`) with optional minimum RVOL filter.
  - Configurable breakout displacement buffer (`None`, `Ticks`,
    `% of ORB width`) to filter 1-tick sweeps.
  - `Break & Retest` detection (`ORB↑ RT` / `ORB↓ RT`) and `Failed Breakout`
    bull/bear trap detection (`ORB↑ FAIL` / `ORB↓ FAIL`) with dedicated
    markers, `alertcondition()` selectors, and dynamic `alert()` messages.
- **Dynamic Measured-Move Extensions (`±0.5x`, `±1.0x`, `±1.5x`, `±2.0x`):**
  Progressive active-side reveal mode (`Dynamic (active breakout side)`),
  `Both sides`, and `Off` with managed multi-session FIFO eviction.
- **Context & Empirical Hit-Rate `Mini-HUD`:** Live session state (with signed
  `x ORB` excursion), regime diagnostics, `Time-of-Day RVOL`, and
  timeframe-invariant empirical `+0.5x` and `+1.0x` first-breakout hit rates
  across loaded sessions.
- **Production-audit hardening merged from `codex/production-audit-2026-09-06`:**
  - Contextual `lookahead` (`chartAboveOpeningRange ? barmerge.lookahead_off : barmerge.lookahead_on`) so higher-timeframe charts (`60m`/`240m`/`720m`) preserve the confirmed lower-timeframe ORB snapshot without waiting for chart close or losing the range to the day-reset bar.
  - Strict bar completeness (`previousBarComplete`) and confirmation contiguity/freshness (`signalTimesAreValid`) guards rejecting partial bars, inverted OHLC, and stale cross-gap comparisons.
  - Integrated `tests/Invoke-TemporalContracts.ps1` into CI alongside `tests/Invoke-StaticContracts.ps1`, plus `AUDIT.md` and `validation/2026-09-06-*.md`.
- Expanded Data Window outputs to nine hidden plots (`ORB High`, `ORB Low`,
  `ORB Midline`, `Confirmed Signal Close`, `ORB Upper +1.0x`,
  `ORB Lower -1.0x`, `Relative ORB Ratio`, `Confirmation RVOL`, and
  `ORB Regime Code (-1/0/1)`) and expanded deterministic state-machine
  simulation fixtures in `tests/Invoke-StaticContracts.ps1`.

## [1.1.0] - 2026-12-24

### Added

- Configurable opening-range timezone (`America/New_York` default, `Exchange`,
  `America/Chicago`, `Europe/London`, `Asia/Tokyo`, `UTC`) so CME futures and
  CFDs anchor accurately to `09:30` NY.
- `5`-minute ORB and `60`-minute Initial Balance options alongside `15` and
  `30` minutes.
- Optional RTH session-close freeze, anti-spam breakout frequency modes,
  host-chart developing range preview, 50% midline, price labels, multi-session
  FIFO retention (`1..50`), Data Window plots, native `alert()`, configurable
  visual-only banner, `.gitattributes`, `MPL-2.0` `LICENSE`, and GitHub Actions
  CI workflow.

### Fixed

- Fixed `tests/Invoke-StaticContracts.ps1` empty `$PSScriptRoot` crash under
  `powershell.exe -File`, sub-5-minute marker timestamp offset, prior-day
  `09:30` carryover edge case, `bar_index == 0` `ta.change != 0` false trigger,
  and non-divisor sub-timeframe intrabar alignment drift.

## [1.0.0] - 2026-09-04

### Added

- Explicit fail-closed diagnostics for unsupported chart types and timeframes.
- A visible visual-only status warning on chart timeframes above five minutes.
- Dependency-free static contracts and deterministic breakout fixtures.
- A documented support matrix and separate validation evidence gates.
