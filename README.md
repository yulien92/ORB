# ORB Opening Range Box

`ORB_Opening_Range_Box.pine` (`v1.2.0`) is the canonical Pine Script v6 source
for the ORB Opening Range Box indicator by Yulien. It is an institutional
intraday market-context engine featuring global session presets, configurable
breakout confirmation timeframe, out-of-sample ORB regime diagnostics
(`Relative ORB Width` & `% Daily ATR`), `Time-of-Day RVOL`, displacement
buffers, `Break & Retest` and `Failed Breakout` trap signals, dynamic
measured-move extensions (`±0.5x..±2.0x`), and an empirical ticker hit-rate
`Mini-HUD`.

This indicator provides market context. It is not an automatic trade-entry or
trade-exit system.

## Supported chart context

The ORB rectangle supports:

- standard chart types that use actual market OHLC prices;
- time-based intraday charts; and
- any intraday chart timeframe.

The complete signal engine supports standard intraday chart timeframes at or
below the selected **Confirmation candle timeframe** (`1m`, `3m`, `5m` default,
or `15m`) that **evenly divide** that confirmation period (`confirmSeconds %
chartSeconds == 0`). For the default `5m` confirmation timeframe, supported
full-mode chart timeframes are `5m`, `1m`, `30s`, `15s`, `10s`, `5s`, and `1s`.

### Visual-only mode

On chart timeframes larger than the confirmation timeframe (or non-divisor
sub-timeframes such as `2m`, `3m`, `4m`, or `45s` under `5m` confirmation), the
ORB rectangle, midline, dynamic extensions, regime diagnostics, and `Mini-HUD`
remain active while confirmation alerts and markers are disabled. Visual-only
mode skips issuing lower-timeframe confirmation `request.security()` calls and
displays a configurable status banner (`Full`, `Compact`, or `Hidden`).

The script stops fail-closed with a clear runtime error on daily or higher
timeframes, tick charts, invalid custom session boundaries, and non-standard
chart types (Heikin-Ashi, Renko, Kagi, Line Break, Range, Point & Figure).

## Core quantitative and visual capabilities (`v1.2.0`)

### 1. Global session presets & configurable confirmation timeframe

- **Session presets:** `NY Cash (09:30–16:00)` (default),
  `London (08:00–16:30)`, `Tokyo (09:00–15:00)`, and `Custom` (`HH:MM–HH:MM`
  in 5-minute steps).
- **Automatic preset timezone matching:** `Preset default` automatically anchors
  NY to `America/New_York` (ensuring CME futures `ES1!`/`NQ1!` and CFDs align
  to the `09:30` US cash open), London to `Europe/London`, and Tokyo to
  `Asia/Tokyo`, or allows explicit override (`America/New_York`, `Exchange`,
  `America/Chicago`, `Europe/London`, `Asia/Tokyo`, `UTC`).
- **Opening range durations:** `5`, `15`, `30`, or `60` minutes (Initial
  Balance), automatically selecting an aligned higher-timeframe request grid so
  24-hour futures and Extended Trading Hours (ETH) sessions compute exact range
  boundaries.

### 2. ORB Regime Diagnostics (`Relative ORB Width` & `% Daily ATR`)

- **Out-of-sample `Relative ORB Width`:** Inside the opening-range security
  context, each newly confirmed ORB width is compared strictly out-of-sample
  against the rolling mean of the prior `N` confirmed sessions (`20` by
  default) before appending today's width—providing a full `N`-session baseline
  even on short-lookback sub-minute charts.
- **`% of Daily ATR`:** Compares today's ORB width against the prior closed
  `Daily ATR(14)` (`ta.atr(atrLength)[1]`, zero intraday repainting).
- **Regime classification:** Classifies each session as `Compressed` (`<= 0.65x
  Avg`), `Normal`, or `Extended` (`>= 1.40x Avg`).

### 3. Breakout Quality: `Time-of-Day RVOL`, Buffer, `Break & Retest` & `Failed Breakout`

- **`O(1)` `Time-of-Day RVOL` ring buffer:** Compares each closed confirmation
  candle's `volume[1]` strictly out-of-sample against the exact same intraday
  minute-of-day slot over the prior `N` sessions (`15` by default), avoiding
  opening-bell SMA distortion. Can be used purely as context (in HUD, Data
  Window, and alerts) or enforced as a minimum breakout threshold.
- **Breakout displacement buffer:** Optional `Ticks` or `% of ORB width`
  minimum clearance beyond `ORB High` / `ORB Low` to filter 1-tick liquidity
  sweeps.
- **`Break & Retest` (`ORB↑ RT` / `ORB↓ RT`):** Detects subsequent confirmation
  candles during an active breakout leg that pull back into the broken ORB
  boundary tolerance (without losing the 50% midline) and close back beyond the
  trigger level (at most once per breakout leg).
- **`Failed Breakout` trap detection (`ORB↑ FAIL` / `ORB↓ FAIL`):** Detects
  active breakouts that fail to reach the `±1.0x` measured-move target and
  close back inside the ORB within `N` confirmation bars (`12` by default).

### 4. Dynamic Measured-Move Extensions (`±0.5x`, `±1.0x`, `±1.5x`, `±2.0x`)

- **Progressive disclosure (`Dynamic (active breakout side)` default):** Keeps
  the chart clean while price trades inside the range, revealing `+0.5x/+1.0x`
  (and optional `+1.5x/+2.0x`) extensions only after an upper breakout, and
  `-0.5x/-1.0x` (and `-1.5x/-2.0x`) only after a lower breakout (`Both sides`
  and `Off` modes are also available).
- All boxes, midlines, price labels, extension lines/labels, and signal markers
  follow a bounded multi-session FIFO lifecycle (`1..50` sessions).

### 5. Context & Empirical Hit-Rate `Mini-HUD`

- Displays live session state (with signed excursion in `x ORB`), ORB width and
  regime (`x Avg`, `% ATR`, `Compressed` / `Normal` / `Extended`), confirmation
  `Time-of-Day RVOL`, and **timeframe-invariant empirical hit rates** (`%` of
  loaded breakout sessions where the first confirmed breakout reached `+0.5x`
  and `+1.0x` before touching the opposite ORB border; single-bar whipsaws fail
  closed).

## Data Window outputs and Alerts

### Data Window & `input.source` outputs (`display.data_window`)

1. `ORB High` (`{{plot_0}}`)
2. `ORB Low` (`{{plot_1}}`)
3. `ORB Midline` (`{{plot_2}}`)
4. `Confirmed Signal Close` (`{{plot_3}}`)
5. `ORB Upper +1.0x` (`{{plot_4}}`)
6. `ORB Lower -1.0x` (`{{plot_5}}`)
7. `Relative ORB Ratio` (`{{plot_6}}`)
8. `Confirmation RVOL` (`{{plot_7}}`)
9. `ORB Regime Code (-1/0/1)` (`{{plot_8}}`)

### Configuring TradingView alerts without delay

1. **Recommended — Dynamic `alert()` calls (`Any alert() function call`):**
   Enforces `alert.freq_once_per_bar` in code and includes exact prices,
   `±0.5x / ±1.0x` targets, `Time-of-Day RVOL`, and ORB Regime across all six
   setups.
2. **Condition selectors (`alertcondition()`):**
   - `ORB — Upper breakout`
   - `ORB — Lower breakout`
   - `ORB — Upper Break & Retest`
   - `ORB — Lower Break & Retest`
   - `ORB — Failed Upper Breakout (Trap)`
   - `ORB — Failed Lower Breakout (Trap)`

   Set **Trigger** to **`Once Per Bar`** (never `Once Per Bar Close`, which
   adds a one-bar delay because confirmed `[1]` values publish at the opening
   tick of the following bar).

## Local validation

Run the dependency-free static, AST-operator, mutation, and state-machine
simulation contracts from Windows PowerShell 5.1 or PowerShell 7+:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Invoke-StaticContracts.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Invoke-TemporalContracts.ps1
```

### Current revision hashes (`v1.2.0`)

- Canonical LF SHA-256:
  `F9C2F9BE3C3A38178D4EEED632951F32856E1A53C0C65231B50DA87075BDE758`
- Executable-normalized SHA-256 (`44341` chars):
  `1F285E7ED93A017EBC29EC20BB06FD77EB97F58FC7D5FF027A4EDC2920370E40`

## Evidence gates

These gates are independent and must be reported separately:

| Gate | Current status |
| --- | --- |
| Local static, temporal, AST-operator, mutation, and simulation contracts | Passed (`v1.2.0`): 93 static + 61 temporal tests |
| Pine v6 compilation in TradingView | Passed for prior `v1.0.0` revision (`validation/2026-09-04-tradingview-visual-only.md`); pending re-run for `v1.2.0` |
| Supported full-mode & visual-only runtime activation | Passed for prior revision; pending isolated re-run for `v1.2.0` |
| Global session presets (`NY` / `London` / `Tokyo` / CME futures) | Covered by local contracts; pending TradingView chart verification for `v1.2.0` |
| Bar Replay markers, dynamic extensions, Retest/Failed ORB & Mini-HUD | Covered by local state-machine fixtures; pending TradingView Bar Replay verification for `v1.2.0` |
| Uninterrupted live day-rollover cleanup | Not yet verified in live realtime for `v1.2.0` |
| Live server alert delivery (`Once Per Bar` / `alert()`) | Not yet verified in live realtime for `v1.2.0` |
| TradingView cloud save/publication | Not performed |

Passing local contracts is not evidence that any TradingView runtime,
publication, or live-alert gate passed.

See the [`validation`](validation/) directory for historical revision-specific
TradingView runtime records and their documented limitations.

## Documentation map (humans & AI agents)

- [`AGENTS.md`](AGENTS.md) — Operating manual, invariants, and validation workflow for AI coding agents.
- [`CLAUDE.md`](CLAUDE.md) — Entry-point shim for Claude Code redirecting to `AGENTS.md`.
- [`SPECS.md`](SPECS.md) — Formal technical specification of modes, sessions, `request.security()`, state machines, outputs, and alerts.
- [`MEMORY.md`](MEMORY.md) — Architectural decisions, resolved gotchas, revision hash ledger, and open TradingView runtime gates.
- [`CHANGELOG.md`](CHANGELOG.md) — Version history and notable user-visible changes.
- [`AUDIT.md`](AUDIT.md) — Production audit matrix and gate definitions.
- [`validation/`](validation/) — Revision-specific TradingView runtime evidence logs.
