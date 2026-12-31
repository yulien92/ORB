# Technical Specification — ORB Opening Range Box (`v1.2.0`)

Authoritative behavioral contract for `ORB_Opening_Range_Box.pine` (Pine Script v6).

## 1. Chart Context & Operating Modes

| Condition | Mode | Behavior |
| --- | --- | --- |
| `not chart.is_standard` | Invalid | `runtime.error(...)` |
| `not timeframe.isintraday or timeframe.isticks` | Invalid | `runtime.error(...)` |
| `rthCloseMinuteOfDay <= openMinuteOfDay + orbDurationMinutes` | Invalid | `runtime.error(...)` |
| Standard intraday AND `chartSeconds <= confirmSeconds` AND `confirmSeconds % chartSeconds == 0` | Full | Rectangle, developing preview, extensions, regime, Mini-HUD, confirmation signals, markers, alerts |
| Standard intraday AND (higher timeframe OR non-divisor sub-timeframe) | Visual-only | Rectangle, developing preview, extensions, regime, Mini-HUD; confirmation `request.security` skips lower TF; signals/markers/alerts forced `false` |

Default `confirmTimeframe` is `"5"` (options: `"1"`, `"3"`, `"5"`, `"15"`). Under `"5"`, full mode is enabled on `5m`, `1m`, `30s`, `15s`, `10s`, `5s`, `1s`; `2m`, `3m`, `4m`, `45s` run in visual-only mode.

## 2. Session Presets, Timezones & Request Alignment

| Preset | Open | Close | Default Timezone |
| --- | --- | --- | --- |
| `NY Cash (09:30–16:00)` | `09:30` | `16:00` | `America/New_York` |
| `London (08:00–16:30)` | `08:00` | `16:30` | `Europe/London` |
| `Tokyo (09:00–15:00)` | `09:00` | `15:00` | `Asia/Tokyo` |
| `Custom` | `customOpenHour:customOpenMinute` | `customCloseHour:customCloseMinute` | `America/New_York` |

- `orbTimezoneChoice = "Preset default"` uses the table above; `"Exchange"` resolves to `syminfo.timezone`; explicit IANA zones override both.
- Every `year()`, `month()`, `dayofmonth()`, `hour()`, `minute()` call passes `effectiveTimezone` explicitly.
- Opening range durations (`orbTimeframe`): `"5"`, `"15"` (default), `"30"`, `"60"`.
- `orbRequestTimeframe` alignment:
  - `openMinuteOfDay % 30 == 0`: `"30"` when `orbTimeframe == "60"`, else `orbTimeframe`.
  - `openMinuteOfDay % 15 == 0` and `orbTimeframe != "5"`: `"15"`.
  - Otherwise: `"5"`.
- `restrictToRth = true` (default) freezes right edges at session close and suppresses confirmation signals outside `[openMinuteOfDay, rthCloseMinuteOfDay)`.

## 3. `request.security()` Topology (Exactly 3 Calls)

All three calls use `gaps = barmerge.gaps_off` with strictly closed `[1]`/`[2]` expressions (zero future leakage):

1. **Opening range + out-of-sample width ratio** (`timeframe = orbRequestTimeframe`, `lookahead = chartAboveOpeningRange ? barmerge.lookahead_off : barmerge.lookahead_on`):
   `f_openingRange()` returns `[time[1], confirmedHigh, confirmedLow, openingTime, publishedAvgWidth, publishedWidthRatio]`.
   - Contextual lookahead: `lookahead_off` when `chartTimeframeSeconds > orbRequestSeconds` selects the last intrabar snapshot on `60m`/`240m`/`720m` charts instead of only the day-reset snapshot; `lookahead_on` applies on chart timeframes `<= orbRequestTimeframe`.
   - `previousBarSameDay` and `previousBarComplete` (`time_close[1] - time[1] == expectedBarMs` and `high[1] >= low[1]`) prevent partial/inverted bars and prior-day open carryover.
   - `baselineAvg = array.avg(priorWidths)` is computed *before* pushing `todayWidth` (strictly out-of-sample, max `regimeLookback` entries, default `20`).
2. **Prior Daily ATR** (`timeframe = "D"`, `lookahead = barmerge.lookahead_on`):
   `ta.atr(atrLength)[1]` (default `atrLength = 14`).
3. **Confirmation candles + O(1) Time-of-Day RVOL** (`timeframe = signalRequestTimeframe`, `lookahead = barmerge.lookahead_on`):
   `signalRequestTimeframe` is `confirmTimeframe` in Full mode, `timeframe.period` in Visual-only mode (avoids loading an unused lower-TF series).
   `f_confirmationContext()` returns `[time[1], time_close[1], time_close[2], open[1], high[1], low[1], close[1], close[2], publishedRvol]`.
   - Ring buffer: `matrix<float>(1440, rvolLookback, 0.0)` indexed by minute-of-day slot (default `rvolLookback = 15`). `publishedRvol` divides `volume[1]` by the prior mean of the same slot before updating the buffer.

## 4. Signal & State-Machine Contracts

- **New confirmed candle guard**: `not na(closedConfirmTime) and not na(closedConfirmTime[1]) and closedConfirmTime != closedConfirmTime[1]` (avoids Pine v6 `na != 0` evaluating `true` on `bar_index == 0`).
- **Temporal completeness & contiguity guard (`signalTimesAreValid`)**: requires non-`na` closes/timestamps, complete confirmation bar duration (`closedConfirmCloseTime - closedConfirmTime == confirmDurationMs`), contiguous prior candle (`precedingConfirmCloseTime == closedConfirmTime`), and fresh observation (`closedConfirmCloseTime <= time_close` and `time - closedConfirmCloseTime < confirmDurationMs`).
- **Displacement buffer** (`breakoutBuffer`): `"None"` (`0.0`), `"Ticks"` (`bufferTicks * syminfo.mintick`), `"% of ORB width"` (`rangeWidth * bufferOrbPct * 0.01`).
  - `upperTriggerLevel = rangeHigh + breakoutBuffer`
  - `lowerTriggerLevel = rangeLow - breakoutBuffer`
- **Primary breakouts** (all require `confirmSignalsAvailable`, `newConfirmedCandle`, `rangeIsAvailable`, `withinSignalSession`, `signalTimesAreValid`, `passesRvolFilter`):
  - Upper: `closedConfirmClose > upperTriggerLevel and precedingConfirmClose <= upperTriggerLevel` (strict `>` / `<=`).
  - Lower: `closedConfirmClose < lowerTriggerLevel and precedingConfirmClose >= lowerTriggerLevel` (strict `<` / `>=`).
- **Frequency filter** (`signalFrequencyMode`): `"Every confirmed crossing"` (default), `"First breakout per direction"`, `"First breakout of session"`.
- **Secondary setups** (evaluated only when `not upperBreakout and not lowerBreakout` on active legs, so they never co-fire with primary breakouts or full-range reversals):
  - **Retest tolerance**: `math.max(syminfo.mintick * 2.0, rangeWidth * 0.10)`.
  - **Upper Retest (`ORB↑ RT`)**: once per upper leg; `closedConfirmLow <= rangeHigh + retestTolerance`, `closedConfirmLow >= rangeMidPrice`, `closedConfirmClose > upperTriggerLevel`.
  - **Lower Retest (`ORB↓ RT`)**: symmetric below `rangeLow` / `rangeMidPrice`.
  - **Failed Upper Breakout (`ORB↑ FAIL`)**: closes `< rangeHigh` before reaching `rangeHigh + rangeWidth` (`+1.0x`) within `failedBreakoutMaxBars` confirmation bars (default `12`).
  - **Failed Lower Breakout (`ORB↓ FAIL`)**: symmetric closing `> rangeLow` before reaching `-1.0x`.

## 5. Regime Diagnostics & Empirical Hit-Rate

- `orbDailyAtrPct = (rangeWidth / confirmedDailyAtr) * 100.0` (when `confirmedDailyAtr > 0`).
- `orbRegimeLabel`:
  - `Pending` when `not rangeIsAvailable`.
  - `Compressed` when `relativeOrbRatio <= compressedThreshold` (default `0.65`).
  - `Extended` when `relativeOrbRatio >= extendedThreshold` (default `1.40`).
  - `Normal` otherwise (including initial warmup when `relativeOrbRatio` is `na`).
- **Empirical hit-rate** (first confirmed breakout per session, evaluated on closed confirmation-candle `high`/`low`):
  - Tracks whether `+0.5x` and `+1.0x` are hit before touching the opposite ORB border.
  - Fails closed on opposite-border touches and ambiguous single-bar whipsaws.

## 6. Visual Object Lifecycle

- Indicator limits: `max_boxes_count = 100`, `max_lines_count = 500`, `max_labels_count = 500`.
- `historyDays` (`1..50`, default `1`) governs FIFO eviction across `sessionBoxes`, `sessionMidlines`, `sessionPriceLabels`, `sessionExtensionLines`, `sessionExtensionLabels`, and `signalLabels`.
- Outgoing sessions snap right edges to `lastActiveCloseTime` on `chartNewDay`.
- Static box styling (`border_color`, `border_width`, `bgcolor`) is set once at `box.new()`; only horizontal right coordinates update per bar.
- Developing preview uses host-chart OHLC with `line.style_dashed` and never triggers alerts.
- Measured-move extensions (`±0.5x`, `±1.0x`, optional `±1.5x`, `±2.0x`) default to `"Dynamic (active breakout side)"` (also `"Both sides"` and `"Off"`).
- Sub-5m signal markers place at `markerBarTime = math.max(nz(closedConfirmTime, time), nz(time[1], nz(closedConfirmTime, time)))`.
- Signal labels cap at 320 entries before deleting oldest to stay under `max_labels_count = 500`.
- Both `signalStatusTable` and `miniHudTable` update only inside `if barstate.islast`.

## 7. Data Window Outputs (`display.data_window`)

| Index | Title | Value |
| --- | --- | --- |
| `{{plot_0}}` | `ORB High` | `activeRangeHigh` |
| `{{plot_1}}` | `ORB Low` | `activeRangeLow` |
| `{{plot_2}}` | `ORB Midline` | `activeRangeMid` |
| `{{plot_3}}` | `Confirmed Signal Close` | `activeConfirmClose` |
| `{{plot_4}}` | `ORB Upper +1.0x` | `activeUpperFullExt` |
| `{{plot_5}}` | `ORB Lower -1.0x` | `activeLowerFullExt` |
| `{{plot_6}}` | `Relative ORB Ratio` | `activeRelativeOrbRatio` |
| `{{plot_7}}` | `Confirmation RVOL` | `activeConfirmRvol` |
| `{{plot_8}}` | `ORB Regime Code (-1/0/1)` | `orbRegimeCode` |

## 8. Alert Contract

- Six `alertcondition()` selectors: Upper breakout, Lower breakout, Upper Break & Retest, Lower Break & Retest, Failed Upper Breakout (Trap), Failed Lower Breakout (Trap).
  - Required TradingView UI trigger setting: **`Once Per Bar`** (closed `[1]` values arrive on the opening tick of the next bar; `Once Per Bar Close` adds a full-bar delay).
- Six matching dynamic `alert(..., freq = alert.freq_once_per_bar)` calls (gated by `enableDynamicAlerts`) carrying formatted prices, `±0.5x / ±1.0x` targets, RVOL, and regime.
