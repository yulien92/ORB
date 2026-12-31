# AGENTS.md

Operating manual for AI coding agents working on **ORB Opening Range Box** (`ORB_Opening_Range_Box.pine`, Pine Script v6, `v1.2.0`).

## Source of Truth

- `ORB_Opening_Range_Box.pine` — canonical indicator source (Pine v6, UTF-8 without BOM, `LF`).
- `tests/Invoke-StaticContracts.ps1` — dependency-free static, AST-operator, mutation, and state-machine test runner (pure 7-bit ASCII, `CRLF`).
- `tests/Invoke-TemporalContracts.ps1` — source-predicate mutation, LTF snapshot mapping, opening-bar, and calendar/DST contract runner (pure 7-bit ASCII, `CRLF`).
- `.github/workflows/ci.yml` — CI running both test runners on Windows PowerShell 5.1 and PowerShell 7+.

## Context Pointers

Load only the document matching the current branch of work:

- **Contract**: read [SPECS.md](SPECS.md) when modifying sessions, timezones, `request.security()`, breakout/retest/trap rules, RVOL, extensions, Mini-HUD, Data Window plots, or alert signatures.
- **History**: read [MEMORY.md](MEMORY.md) before altering architecture, changing PowerShell test helpers, investigating past regressions, or updating evidence gates.
- **User-facing**: read [README.md](README.md) when updating installation, alert setup instructions, supported chart matrix, or published revision hashes.
- **Runtime evidence**: read [validation/](validation/) and [AUDIT.md](AUDIT.md) when claiming TradingView compile/runtime/replay/alert status.

## Validation Command

Run after every edit to `.pine`, `.ps1`, `.md`, or CI files:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Invoke-StaticContracts.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Invoke-TemporalContracts.ps1
```

Expect `Static contracts: 93 passed, 0 failed`, `Temporal contracts: 61 passed, 0 failed`, and exit code `0`.

## Hard Invariants

1. **Zero lookahead leak**: keep every `request.security()` value sourced from closed bars (`[1]` / `[2]`) when paired with `barmerge.lookahead_on`.
2. **Fail-closed context guards**: preserve `chart.is_standard`, `timeframe.isintraday`, `not timeframe.isticks`, and `rthCloseMinuteOfDay > openMinuteOfDay + orbDurationMinutes` runtime errors, plus exact divisor alignment (`confirmSeconds % chartTimeframeSeconds == 0`) for full signal mode.
3. **Encoding & line endings**: keep `.pine`, `.md`, `.yml`, `.yaml` as UTF-8 without BOM with `LF` (`.gitattributes`), and keep `tests/Invoke-StaticContracts.ps1` pure 7-bit ASCII with `CRLF` so Windows PowerShell 5.1 `-File` parses without encoding corruption.
4. **Honest evidence gates**: treat local static contracts, TradingView Pine v6 compilation, Bar Replay, live rollover, live server alerts, and cloud publication as independent gates. Record only directly observed runtime evidence.
5. **Hash sync**: whenever `ORB_Opening_Range_Box.pine` changes, update the canonical LF SHA-256 and executable-normalized SHA-256 reported by `Invoke-StaticContracts.ps1` inside `README.md` and `MEMORY.md`.

## Change Workflow

1. Read the relevant pointer above (`SPECS.md`, `MEMORY.md`, or `validation/`).
2. Make the minimal edit in `ORB_Opening_Range_Box.pine` (bump header version and `CHANGELOG.md` when behavior changes).
3. Update or add matching contracts and deterministic fixtures in `tests/Invoke-StaticContracts.ps1`.
4. Run `Invoke-StaticContracts.ps1` and confirm exit code `0` with all contracts passing.
5. Sync hashes and affected docs (`README.md`, `SPECS.md`, `MEMORY.md`) before committing.
