# MEMORY.md

Persistent architectural decisions, resolved gotchas, revision hashes, and open runtime gates for AI agents working on this repository.

## Key Decisions & Rationale

- **Non-repainting `[1]` + `barmerge.lookahead_on`**: chosen so historical bars expose confirmed values immediately on the opening tick of the next bar without future price leakage or one-bar historical lag.
- **60-minute IB aggregated from 30-minute bars**: 24-hour futures and ETH sessions anchor hourly candles on `:00` rather than `:30`. Aggregating two confirmed `30m` bars (`09:30–10:00` + `10:00–10:30`) yields an exact `09:30–10:30` Initial Balance.
- **`Preset default` timezone (`America/New_York` for NY Cash)**: using `syminfo.timezone` silently shifted CME index futures (`ES1!`, `NQ1!`, `YM1!`, exchange timezone `America/Chicago`) by +1 hour (10:30 ET instead of 09:30 ET).
- **Exact divisor alignment (`confirmSeconds % chartTimeframeSeconds == 0`)**: non-divisor chart timeframes (`2m`, `3m`, `4m`, `45s` under `5m` confirmation) cause confirmation closes to fall mid-bar, creating historical-vs-realtime drift. Routing them to visual-only mode guarantees deterministic alignment.
- **Out-of-sample baselines (`priorWidths` queue & `slotVolumes` ring matrix)**: computed inside the `request.security()` contexts *before* inserting the current observation, so baselines remain valid even on short-history sub-minute charts.
- **Empirical hit-rate uses closed confirmation bars**: avoids chart-timeframe bias and fails closed on ambiguous single-bar whipsaws hitting both target and opposite border.
- **MPL-2.0 license**: compatible with future TradingView public script publication.

## Resolved Gotchas (Do Not Reintroduce)

- **Windows PowerShell 5.1 `$PSScriptRoot` in `param()` defaults**: `$PSScriptRoot` is empty during `param()` default evaluation under `powershell.exe -File`. Resolve `$scriptDirectory` inside the script body (already fixed in `tests/Invoke-StaticContracts.ps1`).
- **Windows PowerShell 5.1 BOM-less UTF-8 encoding**: non-ASCII characters (like en-dash `–`) in a BOM-less `.ps1` file get misread as Windows-1252 (`â€“`). Keep `tests/Invoke-StaticContracts.ps1` pure 7-bit ASCII (use regex `\u2013` escapes) — enforced by self-check test.
- **Pine Script v6 `na != 0` boolean trap**: `ta.change(x) != 0` evaluates to `true` on `bar_index == 0` when prior value is `na`. Use explicit `not na(x[1]) and x != x[1]`.
- **String literals containing `//` or clock words**: `Invoke-StaticContracts.ps1` uses `Remove-PineLineComments` (string-aware) and `Remove-PineStringLiteralContents` before checking forbidden patterns like implicit-timezone `hour()`/`minute()` calls.
- **Prior-day `09:30` carryover**: halted/illiquid sessions ending on their open bar used to leak into the next day after reset; guarded by `previousBarSameDay`.
- **Sub-5m marker offset**: plotting at `closedConfirmTime` (`time[1]` of `5m`) puts markers on `09:45` instead of `09:49` on a `1m` chart; fixed via `markerBarTime = math.max(nz(closedConfirmTime, time), nz(time[1], ...))`.
- **Alert trigger timing**: selecting `Once Per Bar Close` on `alertcondition()` delays alerts by one full confirmation bar (5 minutes on `5m`). Document `Once Per Bar` and prefer `alert(..., alert.freq_once_per_bar)`.
- **Line ending drift**: `.gitattributes` enforces `LF` for `.pine`/`.md`/`.yml` and `CRLF` for `.ps1`.

## Revision Hash Ledger

| Version | Date | Canonical LF SHA-256 (`ORB_Opening_Range_Box.pine`) | Executable-Normalized SHA-256 | Local Contracts |
| --- | --- | --- | --- | --- |
| `v1.0.0` (visual-only) | 2026-09-04 | `C99717A9C19F07E5FB03691CF48BAEF53FABAEB51CB61E14583D882350EAD04C` (pre-LF) | `70686CA6CF3E0D6AD49A1D70A41CB76AE8F5EEA20926EC3DC2C137B4FEAC7C35` (5,271 chars) | 53 passed |
| `v1.1.0` | 2026-12-24 | `DD86ECF80A65BECBE9F46BEEF2B6643A8E27EC5EBBDBCF8439C1FEAACE650C44` | `69725508E04709805B7A6A98DC9F60FC14822E271AAED0A70A56A358742CA1C8` (17,910 chars) | 90 passed |
| `v1.2.0` | 2026-12-25 | `E4F63E107F327C4D1653C61F34DC2BA3C0418F88C7D8E65D5B80CDA8CCC3E1AC` | `7833DB6FCAC984752F96DAA4A9F20F8B949C99B111DC1D8E4423F683DA826D55` (43,354 chars) | 90 passed |

## Open TradingView Runtime Gates (`v1.2.0`)

Passing local static/simulation contracts does NOT satisfy any gate below. Pending direct verification in TradingView:

1. Pine v6 compilation of `v1.2.0` in TradingView Pine Editor (zero compiler/warning errors).
2. Isolated visual-only activation on `15m` (no pre-existing ORB instance) and full-mode activation on `5m`/`1m`.
3. CME futures (`ES1!`/`NQ1!`) `09:30` `America/New_York` alignment and `London`/`Tokyo` presets.
4. Bar Replay verification of developing preview, dynamic extensions, sub-bar markers, `Break & Retest`, `Failed Breakout`, and `Mini-HUD`.
5. Uninterrupted live exchange-calendar day-rollover FIFO cleanup.
6. Live server alert delivery (`Once Per Bar` for `alertcondition()` and `Any alert() function call`).
7. Cloud save / publication decision (not performed).
