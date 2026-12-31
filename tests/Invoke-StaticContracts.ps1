[CmdletBinding()]
param(
    [string]$SourcePath = '',
    [switch]$SkipRepositoryChecks
)

$ErrorActionPreference = 'Stop'
$script:Passed = 0
$script:Failed = 0

$scriptDirectory = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    $PSScriptRoot
} else {
    Split-Path -Parent $MyInvocation.MyCommand.Definition
}
$repositoryRoot = Split-Path -Parent $scriptDirectory

if ([string]::IsNullOrWhiteSpace($SourcePath)) {
    $SourcePath = Join-Path $repositoryRoot 'ORB_Opening_Range_Box.pine'
}

function Test-Contract {
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [bool]$Condition,

        [string]$Detail = ''
    )

    if ($Condition) {
        $script:Passed++
        Write-Host "PASS: $Name"
        return
    }

    $script:Failed++
    $suffix = if ($Detail) { " - $Detail" } else { '' }
    Write-Host "FAIL: $Name$suffix" -ForegroundColor Red
}

function Test-Regex {
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$Text,

        [Parameter(Mandatory)]
        [string]$Pattern
    )

    Test-Contract -Name $Name -Condition ([regex]::IsMatch(
        $Text,
        $Pattern,
        [System.Text.RegularExpressions.RegexOptions]::Multiline
    )) -Detail "Expected pattern: $Pattern"
}

function Test-NoRegex {
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$Text,

        [Parameter(Mandatory)]
        [string]$Pattern
    )

    Test-Contract -Name $Name -Condition (-not [regex]::IsMatch(
        $Text,
        $Pattern,
        [System.Text.RegularExpressions.RegexOptions]::Multiline
    )) -Detail "Forbidden pattern: $Pattern"
}

function Remove-PineLineComments {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Text
    )

    $builder = [System.Text.StringBuilder]::new($Text.Length)
    $inDoubleQuote = $false
    $inSingleQuote = $false
    $inComment = $false
    $length = $Text.Length

    for ($i = 0; $i -lt $length; $i++) {
        $ch = $Text[$i]

        if ($inComment) {
            if ($ch -eq "`r" -or $ch -eq "`n") {
                $inComment = $false
                [void]$builder.Append($ch)
            }
            continue
        }

        if ($inDoubleQuote) {
            [void]$builder.Append($ch)
            if ($ch -eq '\' -and ($i + 1) -lt $length) {
                $i++
                [void]$builder.Append($Text[$i])
                continue
            }
            if ($ch -eq '"') {
                $inDoubleQuote = $false
            }
            continue
        }

        if ($inSingleQuote) {
            [void]$builder.Append($ch)
            if ($ch -eq '\' -and ($i + 1) -lt $length) {
                $i++
                [void]$builder.Append($Text[$i])
                continue
            }
            if ($ch -eq "'") {
                $inSingleQuote = $false
            }
            continue
        }

        if ($ch -eq '"') {
            $inDoubleQuote = $true
            [void]$builder.Append($ch)
            continue
        }

        if ($ch -eq "'") {
            $inSingleQuote = $true
            [void]$builder.Append($ch)
            continue
        }

        if ($ch -eq '/' -and ($i + 1) -lt $length -and $Text[$i + 1] -eq '/') {
            $inComment = $true
            $i++
            continue
        }

        [void]$builder.Append($ch)
    }

    return $builder.ToString()
}

function Remove-PineStringLiteralContents {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$CodeWithoutComments
    )

    $builder = [System.Text.StringBuilder]::new($CodeWithoutComments.Length)
    $inDouble = $false
    $inSingle = $false

    for ($i = 0; $i -lt $CodeWithoutComments.Length; $i++) {
        $ch = $CodeWithoutComments[$i]
        if ($inDouble) {
            if ($ch -eq '\' -and ($i + 1) -lt $CodeWithoutComments.Length) { $i++; continue }
            if ($ch -eq '"') {
                $inDouble = $false
                [void]$builder.Append('"')
            }
            continue
        }
        if ($inSingle) {
            if ($ch -eq '\' -and ($i + 1) -lt $CodeWithoutComments.Length) { $i++; continue }
            if ($ch -eq "'") {
                $inSingle = $false
                [void]$builder.Append("'")
            }
            continue
        }
        if ($ch -eq '"') {
            $inDouble = $true
            [void]$builder.Append('"')
            continue
        }
        if ($ch -eq "'") {
            $inSingle = $true
            [void]$builder.Append("'")
            continue
        }
        [void]$builder.Append($ch)
    }

    return $builder.ToString()
}

function Get-ExecutableNormalizedInfo {
    param(
        [Parameter(Mandatory)]
        [string]$CodeWithoutComments
    )

    $normalized = $CodeWithoutComments -replace '\s+', ''
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($normalized)
        $hash = ([System.BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToUpperInvariant()
        return @{
            Normalized = $normalized
            Length     = $normalized.Length
            Sha256     = $hash
        }
    } finally {
        $sha.Dispose()
    }
}

function Get-BalancedDelimiterStatus {
    param(
        [Parameter(Mandatory)]
        [string]$CodeWithoutComments
    )

    $inDouble = $false
    $inSingle = $false
    $parenDepth = 0
    $bracketDepth = 0

    for ($i = 0; $i -lt $CodeWithoutComments.Length; $i++) {
        $ch = $CodeWithoutComments[$i]
        if ($inDouble) {
            if ($ch -eq '\' -and ($i + 1) -lt $CodeWithoutComments.Length) { $i++; continue }
            if ($ch -eq '"') { $inDouble = $false }
            continue
        }
        if ($inSingle) {
            if ($ch -eq '\' -and ($i + 1) -lt $CodeWithoutComments.Length) { $i++; continue }
            if ($ch -eq "'") { $inSingle = $false }
            continue
        }
        if ($ch -eq '"') { $inDouble = $true; continue }
        if ($ch -eq "'") { $inSingle = $true; continue }

        switch ($ch) {
            '(' { $parenDepth++ }
            ')' { $parenDepth--; if ($parenDepth -lt 0) { return $false } }
            '[' { $bracketDepth++ }
            ']' { $bracketDepth--; if ($bracketDepth -lt 0) { return $false } }
        }
    }

    return (-not $inDouble) -and (-not $inSingle) -and ($parenDepth -eq 0) -and ($bracketDepth -eq 0)
}

function Get-PineBreakoutOperators {
    param(
        [Parameter(Mandatory)]
        [string]$CodeWithoutComments
    )

    $upperPattern = 'bool\s+rawUpperBreakout\s*=\s*\([\s\S]*?closedConfirmClose\s*(>=|<=|>|<|==)\s*upperTriggerLevel\s+and\s+precedingConfirmClose\s*(>=|<=|>|<|==)\s*upperTriggerLevel\)'
    $lowerPattern = 'bool\s+rawLowerBreakout\s*=\s*\([\s\S]*?closedConfirmClose\s*(>=|<=|>|<|==)\s*lowerTriggerLevel\s+and\s+precedingConfirmClose\s*(>=|<=|>|<|==)\s*lowerTriggerLevel\)'

    $upperMatch = [regex]::Match($CodeWithoutComments, $upperPattern)
    $lowerMatch = [regex]::Match($CodeWithoutComments, $lowerPattern)

    if (-not $upperMatch.Success -or -not $lowerMatch.Success) {
        return $null
    }

    return @{
        UpperCurrentOp  = $upperMatch.Groups[1].Value
        UpperPreviousOp = $upperMatch.Groups[2].Value
        LowerCurrentOp  = $lowerMatch.Groups[1].Value
        LowerPreviousOp = $lowerMatch.Groups[2].Value
    }
}

function Invoke-Comparison {
    param(
        [double]$Left,
        [string]$Operator,
        [double]$Right
    )

    switch ($Operator) {
        '>'  { return ($Left -gt $Right) }
        '>=' { return ($Left -ge $Right) }
        '<'  { return ($Left -lt $Right) }
        '<=' { return ($Left -le $Right) }
        '==' { return ($Left -eq $Right) }
        default { throw "Unsupported operator: $Operator" }
    }
}

function Get-BreakoutDirection {
    param(
        [Parameter(Mandatory)]
        [hashtable]$Operators,
        [double]$CurrentClose,
        [double]$PreviousClose,
        [double]$RangeHigh,
        [double]$RangeLow,
        [double]$Buffer = 0.0,
        [bool]$SignalsAvailable = $true,
        [bool]$RangeIsAvailable = $true,
        [bool]$IsNewConfirmedCandle = $true,
        [bool]$WithinSignalSession = $true,
        [bool]$PassesRvolFilter = $true
    )

    if (-not $SignalsAvailable -or -not $RangeIsAvailable -or -not $IsNewConfirmedCandle -or -not $WithinSignalSession -or -not $PassesRvolFilter) {
        return 'None'
    }

    $upperTrigger = $RangeHigh + $Buffer
    $lowerTrigger = $RangeLow - $Buffer

    $isUpper = (Invoke-Comparison -Left $CurrentClose -Operator $Operators.UpperCurrentOp -Right $upperTrigger) -and
               (Invoke-Comparison -Left $PreviousClose -Operator $Operators.UpperPreviousOp -Right $upperTrigger)

    if ($isUpper) {
        return 'Upper'
    }

    $isLower = (Invoke-Comparison -Left $CurrentClose -Operator $Operators.LowerCurrentOp -Right $lowerTrigger) -and
               (Invoke-Comparison -Left $PreviousClose -Operator $Operators.LowerPreviousOp -Right $lowerTrigger)

    if ($isLower) {
        return 'Lower'
    }

    return 'None'
}

function Get-OrbRegimeClassification {
    param(
        [bool]$RangeIsAvailable = $true,
        [Nullable[double]]$RelativeRatio = $null,
        [double]$CompressedThreshold = 0.65,
        [double]$ExtendedThreshold = 1.40
    )

    if (-not $RangeIsAvailable) {
        return 'Pending'
    }
    if ($null -eq $RelativeRatio) {
        return 'Normal'
    }
    if ($RelativeRatio -le $CompressedThreshold) {
        return 'Compressed'
    }
    if ($RelativeRatio -ge $ExtendedThreshold) {
        return 'Extended'
    }
    return 'Normal'
}

function Invoke-TimeOfDayRvolRingSimulation {
    param(
        [int]$Lookback,
        [hashtable[]]$Events
    )

    $buffers = @{}
    $results = [System.Collections.Generic.List[string]]::new()

    foreach ($evt in $Events) {
        $slot = [int]$evt.Slot
        $vol = [double]$evt.Volume

        if ($vol -le 0) {
            $results.Add('NA')
            continue
        }

        if (-not $buffers.ContainsKey($slot)) {
            $buffers[$slot] = [System.Collections.Generic.Queue[double]]::new()
        }

        $q = $buffers[$slot]
        if ($q.Count -gt 0) {
            $sum = ($q.ToArray() | Measure-Object -Sum).Sum
            $mean = $sum / $q.Count
            $rvol = [Math]::Round($vol / $mean, 2)
            $results.Add($rvol.ToString('0.00', [System.Globalization.CultureInfo]::InvariantCulture))
        } else {
            $results.Add('NA')
        }

        $q.Enqueue($vol)
        while ($q.Count -gt $Lookback) {
            [void]$q.Dequeue()
        }
    }

    return ($results -join ',')
}

function Invoke-SecondarySetupSimulation {
    param(
        [double]$RangeHigh,
        [double]$RangeLow,
        [double]$Buffer = 0.0,
        [int]$MaxFailureBars = 12,
        [double]$Mintick = 0.01,
        [hashtable[]]$Candles
    )

    $rangeWidth = $RangeHigh - $RangeLow
    $rangeMid = ($RangeHigh + $RangeLow) * 0.5
    $upperTrigger = $RangeHigh + $Buffer
    $lowerTrigger = $RangeLow - $Buffer
    $retestTol = [Math]::Max($Mintick * 2.0, $rangeWidth * 0.10)

    $upperLegActive = $false
    $lowerLegActive = $false
    $barsInUpper = 0
    $barsInLower = 0
    $upperReachedFull = $false
    $lowerReachedFull = $false
    $upperRetestFired = $false
    $lowerRetestFired = $false

    $prevClose = [double]$Candles[0].PrevClose
    $events = [System.Collections.Generic.List[string]]::new()

    foreach ($c in $Candles) {
        $hi = [double]$c.High
        $lo = [double]$c.Low
        $cl = [double]$c.Close

        $upperBo = ($cl -gt $upperTrigger) -and ($prevClose -le $upperTrigger)
        $lowerBo = ($cl -lt $lowerTrigger) -and ($prevClose -ge $lowerTrigger)
        $upperRt = $false
        $lowerRt = $false
        $failedUp = $false
        $failedDn = $false

        if ($upperLegActive -and -not $upperBo -and -not $lowerBo) {
            $barsInUpper++
            if ($rangeWidth -gt 0 -and $hi -ge ($RangeHigh + $rangeWidth)) {
                $upperReachedFull = $true
            }
            if ($cl -lt $RangeHigh) {
                if (-not $upperReachedFull -and $barsInUpper -le $MaxFailureBars) {
                    $failedUp = $true
                }
                $upperLegActive = $false
            } elseif (-not $upperRetestFired -and $lo -le ($RangeHigh + $retestTol) -and $lo -ge $rangeMid -and $cl -gt $upperTrigger) {
                $upperRt = $true
                $upperRetestFired = $true
            }
        }

        if ($lowerLegActive -and -not $lowerBo -and -not $upperBo) {
            $barsInLower++
            if ($rangeWidth -gt 0 -and $lo -le ($RangeLow - $rangeWidth)) {
                $lowerReachedFull = $true
            }
            if ($cl -gt $RangeLow) {
                if (-not $lowerReachedFull -and $barsInLower -le $MaxFailureBars) {
                    $failedDn = $true
                }
                $lowerLegActive = $false
            } elseif (-not $lowerRetestFired -and $hi -ge ($RangeLow - $retestTol) -and $hi -le $rangeMid -and $cl -lt $lowerTrigger) {
                $lowerRt = $true
                $lowerRetestFired = $true
            }
        }

        if ($upperBo) {
            $upperLegActive = $true
            $barsInUpper = 0
            $upperReachedFull = ($rangeWidth -gt 0 -and $hi -ge ($RangeHigh + $rangeWidth))
            $upperRetestFired = $false
            $lowerLegActive = $false
        }
        if ($lowerBo) {
            $lowerLegActive = $true
            $barsInLower = 0
            $lowerReachedFull = ($rangeWidth -gt 0 -and $lo -le ($RangeLow - $rangeWidth))
            $lowerRetestFired = $false
            $upperLegActive = $false
        }

        $barLabels = [System.Collections.Generic.List[string]]::new()
        if ($upperBo) { $barLabels.Add('UpperBO') }
        if ($lowerBo) { $barLabels.Add('LowerBO') }
        if ($upperRt) { $barLabels.Add('UpperRT') }
        if ($lowerRt) { $barLabels.Add('LowerRT') }
        if ($failedUp) { $barLabels.Add('FailedUp') }
        if ($failedDn) { $barLabels.Add('FailedDn') }
        if ($barLabels.Count -eq 0) { $barLabels.Add('None') }

        $events.Add(($barLabels -join '+'))
        $prevClose = $cl
    }

    return ($events -join ',')
}

function Invoke-EmpiricalHitRateSimulation {
    param(
        [hashtable[]]$Sessions
    )

    $total = 0
    $hitHalf = 0
    $hitFull = 0

    foreach ($s in $Sessions) {
        $rh = [double]$s.RangeHigh
        $rl = [double]$s.RangeLow
        $rw = $rh - $rl
        $dir = 0
        $stopped = $false
        $countedHalf = $false
        $countedFull = $false

        foreach ($bar in $s.Bars) {
            $justSet = $false
            if ($dir -eq 0) {
                if ($bar.UpperBO) {
                    $dir = 1; $total++; $justSet = $true
                } elseif ($bar.LowerBO) {
                    $dir = -1; $total++; $justSet = $true
                }
            }

            if ($dir -eq 1 -and -not $stopped) {
                $halfT = $rh + 0.5 * $rw
                $fullT = $rh + 1.0 * $rw
                if (-not $justSet -and $bar.Low -le $rl) {
                    $stopped = $true
                } elseif (-not $justSet -or $bar.Low -gt $rl) {
                    if (-not $countedHalf -and $bar.High -ge $halfT) { $countedHalf = $true; $hitHalf++ }
                    if (-not $countedFull -and $bar.High -ge $fullT) { $countedFull = $true; $hitFull++ }
                }
            } elseif ($dir -eq -1 -and -not $stopped) {
                $halfT = $rl - 0.5 * $rw
                $fullT = $rl - 1.0 * $rw
                if (-not $justSet -and $bar.High -ge $rh) {
                    $stopped = $true
                } elseif (-not $justSet -or $bar.High -lt $rh) {
                    if (-not $countedHalf -and $bar.Low -le $halfT) { $countedHalf = $true; $hitHalf++ }
                    if (-not $countedFull -and $bar.Low -le $fullT) { $countedFull = $true; $hitFull++ }
                }
            }
        }
    }

    return "N=$total,Half=$hitHalf,Full=$hitFull"
}

function Get-FilteredSignalSequence {
    param(
        [Parameter(Mandatory)]
        [string]$Mode,

        [Parameter(Mandatory)]
        [string[]]$RawEvents
    )

    $upperTriggered = $false
    $lowerTriggered = $false
    $emitted = [System.Collections.Generic.List[string]]::new()

    foreach ($evt in $RawEvents) {
        if ($evt -eq 'NewDay') {
            $upperTriggered = $false
            $lowerTriggered = $false
            continue
        }

        if ($evt -eq 'Upper') {
            $allow = ($Mode -eq 'Every confirmed crossing') -or
                     ($Mode -eq 'First breakout per direction' -and -not $upperTriggered) -or
                     ($Mode -eq 'First breakout of session' -and -not $upperTriggered -and -not $lowerTriggered)
            if ($allow) {
                $upperTriggered = $true
                $emitted.Add('Upper')
            } else {
                $emitted.Add('None')
            }
            continue
        }

        if ($evt -eq 'Lower') {
            $allow = ($Mode -eq 'Every confirmed crossing') -or
                     ($Mode -eq 'First breakout per direction' -and -not $lowerTriggered) -or
                     ($Mode -eq 'First breakout of session' -and -not $upperTriggered -and -not $lowerTriggered)
            if ($allow) {
                $lowerTriggered = $true
                $emitted.Add('Lower')
            } else {
                $emitted.Add('None')
            }
        }
    }

    return ($emitted -join ',')
}

function Get-ExpectedOrbMode {
    param(
        [bool]$ChartIsStandard,
        [bool]$ChartIsIntraday,
        [bool]$ChartIsTick,
        [int]$ChartSeconds,
        [int]$ConfirmSeconds = 300
    )

    if (-not $ChartIsStandard -or -not $ChartIsIntraday -or $ChartIsTick) {
        return 'Invalid'
    }

    if ($ChartSeconds -gt 0 -and $ChartSeconds -le $ConfirmSeconds -and ($ConfirmSeconds % $ChartSeconds -eq 0)) {
        return 'Full'
    }

    return 'VisualOnly'
}

function Get-ExpectedMarkerTimestamp {
    param(
        [long]$ClosedConfirmOpenMs,
        [long]$PreviousHostBarOpenMs
    )

    return [Math]::Max($ClosedConfirmOpenMs, $PreviousHostBarOpenMs)
}

if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) {
    throw "Pine source not found: $SourcePath"
}

# Self-test string-aware comment stripper
$stripSample = 'string url = "https://tradingview.com // keep"' + "`n" + 'int x = 1 // remove'
$strippedSample = Remove-PineLineComments -Text $stripSample
Test-Contract -Name 'Comment stripper preserves // inside string literals' -Condition (
    $strippedSample.Contains('https://tradingview.com // keep') -and
    -not $strippedSample.Contains('remove')
)

$sourceBytes = [System.IO.File]::ReadAllBytes($SourcePath)
$strictUtf8 = [System.Text.UTF8Encoding]::new($false, $true)
$source = $strictUtf8.GetString($sourceBytes)
$codeOnly = Remove-PineLineComments -Text $source
$codeWithoutStrings = Remove-PineStringLiteralContents -CodeWithoutComments $codeOnly
$normalizedInfo = Get-ExecutableNormalizedInfo -CodeWithoutComments $codeOnly

# 1. File integrity and syntax hygiene
Test-Contract -Name 'Source is UTF-8 without a BOM' -Condition (
    $sourceBytes.Length -lt 3 -or
    -not ($sourceBytes[0] -eq 0xEF -and $sourceBytes[1] -eq 0xBB -and $sourceBytes[2] -eq 0xBF)
)
Test-NoRegex -Name 'Source contains no Unicode replacement characters' -Text $source -Pattern ([string][char]0xFFFD)
Test-Contract -Name 'Source uses deterministic LF line endings' -Condition (-not $source.Contains("`r"))
Test-NoRegex -Name 'Source contains no trailing whitespace' -Text $source -Pattern '[ \t]+\r?$'
Test-Contract -Name 'Source has balanced parentheses, brackets, and quotes' -Condition (Get-BalancedDelimiterStatus -CodeWithoutComments $codeOnly)
Test-Regex -Name 'Pine version remains v6' -Text $source -Pattern '^//@version=6\r?$'
Test-Regex -Name 'Header declares semantic version 1.2.0' -Text $source -Pattern '^//\s*Version:\s*1\.2\.0\r?$'

# 2. Global session presets, timezone, and confirmation timeframe contracts
Test-Regex -Name 'Global session presets cover NY Cash, London, Tokyo, and Custom' -Text $codeOnly -Pattern 'options\s*=\s*\["NY Cash \(09:30\u201316:00\)",\s*"London \(08:00\u201316:30\)",\s*"Tokyo \(09:00\u201315:00\)",\s*"Custom"\]'
Test-Regex -Name 'Opening range choices support 5, 15, 30, and 60 minutes' -Text $codeOnly -Pattern 'options\s*=\s*\["5",\s*"15",\s*"30",\s*"60"\]'
Test-Regex -Name 'Confirmation timeframe supports 1, 3, 5, and 15 minutes with 5m default' -Text $codeOnly -Pattern 'string\s+confirmTimeframe\s*=\s*input\.timeframe\(\s*\r?\n\s*defval\s*=\s*"5"[\s\S]*?options\s*=\s*\["1",\s*"3",\s*"5",\s*"15"\]'
Test-Regex -Name 'Custom session close before opening range end stops with runtime.error' -Text $codeOnly -Pattern 'if\s+rthCloseMinuteOfDay\s*<=\s*openMinuteOfDay\s*\+\s*orbDurationMinutes\s*\r?\n\s+runtime\.error\s*\('
Test-Regex -Name 'Preset default timezone maps London and Tokyo automatically' -Text $codeOnly -Pattern '"London \(08:00\u201316:30\)"\s*=>\s*"Europe/London"[\s\S]*?"Tokyo \(09:00\u201315:00\)"\s*=>\s*"Asia/Tokyo"'
Test-Regex -Name 'Exchange timezone selection resolves to syminfo.timezone' -Text $codeOnly -Pattern '"Exchange"\s*=>\s*syminfo\.timezone'
Test-NoRegex -Name 'No implicit exchange-timezone date or clock calls remain' -Text $codeWithoutStrings -Pattern '\b(year|month|dayofmonth|hour|minute)\s*\(\s*[^,\)]+\s*\)'
Test-Regex -Name 'Opening range guards against prior-day open bar carryover' -Text $codeOnly -Pattern 'bool\s+previousBarSameDay\s*=\s*not\s+requestedNewDay\s+and\s+not\s+na\(previousDayKey\)\s+and\s+currentDayKey\s*==\s*previousDayKey'

# 3. Request topology and zero-lookahead-leak contracts
$requestSecurityCount = [regex]::Matches($codeOnly, 'request\.security\s*\(').Count
Test-Contract -Name 'Exactly three request.security calls exist (ORB, Daily ATR[1], Confirmation+RVOL)' -Condition ($requestSecurityCount -eq 3) -Detail "Found $requestSecurityCount"
Test-NoRegex -Name 'No lower-timeframe array request is introduced' -Text $codeOnly -Pattern 'request\.security_lower_tf\s*\('
Test-Regex -Name 'Opening range validates complete bar duration and non-inverted OHLC' -Text $codeOnly -Pattern 'time_close\[1\]\s*-\s*time\[1\]\s*==\s*expectedBarMs[\s\S]*?high\[1\]\s*>=\s*low\[1\]'
Test-Regex -Name 'Opening range uses contextual lookahead for charts above ORB timeframe' -Text $codeOnly -Pattern 'lookahead\s*=\s*chartAboveOpeningRange\s*\?\s*barmerge\.lookahead_off\s*:\s*barmerge\.lookahead_on'
Test-Regex -Name 'Opening range publishes strictly confirmed [1] values and out-of-sample width ratio' -Text $codeOnly -Pattern 'accumHigh\s*:=\s*high\[1\][\s\S]*?\[time\[1\],\s*confirmedHigh,\s*confirmedLow,\s*openingTime,\s*publishedAvgWidth,\s*publishedWidthRatio\]'
Test-Regex -Name 'Daily ATR request uses prior closed daily bar [1] with explicit lookahead_on' -Text $codeOnly -Pattern 'timeframe\s*=\s*"D"[\s\S]*?expression\s*=\s*ta\.atr\(atrLength\)\[1\][\s\S]*?lookahead\s*=\s*barmerge\.lookahead_on'
Test-Regex -Name 'Visual-only mode skips unnecessary lower-timeframe confirmation requests' -Text $codeOnly -Pattern 'string\s+signalRequestTimeframe\s*=\s*confirmSignalsAvailable\s*\?\s*confirmTimeframe\s*:\s*timeframe\.period'
Test-Regex -Name 'Confirmation context publishes strictly confirmed [1] and [2] timestamps, OHLC, and RVOL' -Text $codeOnly -Pattern '\[time\[1\],\s*time_close\[1\],\s*time_close\[2\],\s*open\[1\],\s*high\[1\],\s*low\[1\],\s*close\[1\],\s*close\[2\],\s*publishedRvol\]'
Test-Regex -Name 'Confirmation breakouts enforce signalTimesAreValid contiguity and completeness guard' -Text $codeOnly -Pattern 'bool\s+signalTimesAreValid\s*=\s*\([\s\S]*?precedingConfirmCloseTime\s*==\s*closedConfirmTime[\s\S]*?time\s*-\s*closedConfirmCloseTime\s*<\s*confirmDurationMs\)'
Test-Regex -Name 'Developing range preview uses host-chart prices with dashed border' -Text $codeOnly -Pattern 'developingHigh\s*:=\s*high[\s\S]*?border_style\s*=\s*line\.style_dashed'

# 4. Chart context, confirmation divisor alignment, and bar-zero guard
Test-Regex -Name 'Standard chart types are required' -Text $codeOnly -Pattern 'chart\.is_standard'
Test-Regex -Name 'Intraday chart timeframes are required' -Text $codeOnly -Pattern 'timeframe\.isintraday'
Test-Regex -Name 'Tick timeframes are explicitly rejected' -Text $codeOnly -Pattern 'timeframe\.isticks'
Test-Regex -Name 'Confirmation signal engine requires exact divisor alignment of confirmSeconds' -Text $codeOnly -Pattern 'chartTimeframeSeconds\s*<=\s*confirmSeconds\s+and\s*\r?\n\s*confirmSeconds\s*%\s*chartTimeframeSeconds\s*==\s*0'
Test-Regex -Name 'Bar-zero false confirmation trigger is prevented via explicit non-na prior check' -Text $codeOnly -Pattern 'bool\s+newConfirmedCandle\s*=\s*\(\s*\r?\n\s*not\s+na\(closedConfirmTime\)\s+and\s*\r?\n\s*not\s+na\(closedConfirmTime\[1\]\)\s+and\s*\r?\n\s*closedConfirmTime\s*!=\s*closedConfirmTime\[1\]\)'
Test-NoRegex -Name 'Unsafe ta.change != 0 pattern is not used' -Text $codeOnly -Pattern 'ta\.change\s*\('

# 5. Feature 1: ORB Regime Diagnostics (Relative ORB Width & % Daily ATR)
Test-Regex -Name 'Out-of-sample baseline average is computed before appending current session width' -Text $codeOnly -Pattern 'float\s+baselineAvg\s*=\s*array\.avg\(priorWidths\)[\s\S]*?array\.push\(priorWidths,\s*todayWidth\)'
Test-Regex -Name 'ORB regime classifies Compressed, Normal, and Extended against thresholds' -Text $codeOnly -Pattern 'relativeOrbRatio\s*<=\s*compressedThreshold[\s\S]*?"Compressed"[\s\S]*?relativeOrbRatio\s*>=\s*extendedThreshold\s*\?\s*"Extended"\s*:\s*"Normal"'
Test-Regex -Name 'ORB Daily ATR percentage is calculated safely' -Text $codeOnly -Pattern '\(rangeWidth\s*/\s*confirmedDailyAtr\)\s*\*\s*100\.0'

# 6. Feature 2: Time-of-Day RVOL, Displacement Buffer, Break & Retest, and Failed Breakout
Test-Regex -Name 'Time-of-Day RVOL uses an O(1) 1440-slot ring buffer matrix on volume[1]' -Text $codeOnly -Pattern 'var\s+matrix<float>\s+slotVolumes\s*=\s*matrix\.new<float>\(1440,\s*lookback,\s*0\.0\)[\s\S]*?float\s+closedVol\s*=\s*volume\[1\]'
Test-Regex -Name 'Breakout buffer supports None, Ticks, and % of ORB width' -Text $codeOnly -Pattern 'options\s*=\s*\["None",\s*"Ticks",\s*"% of ORB width"\]'
Test-Regex -Name 'Retest and Failed Breakout evaluate strictly on subsequent confirmation bars without co-firing' -Text $codeOnly -Pattern 'if\s+upperLegActive\s+and\s+not\s+upperBreakout\s+and\s+not\s+lowerBreakout[\s\S]*?if\s+lowerLegActive\s+and\s+not\s+lowerBreakout\s+and\s+not\s+upperBreakout'

# 7. Feature 3: Dynamic Measured-Move Extensions & Multi-Session FIFO Cleanup
Test-Regex -Name 'Measured-move extensions support Dynamic, Both sides, and Off modes' -Text $codeOnly -Pattern 'options\s*=\s*\["Dynamic \(active breakout side\)",\s*"Both sides",\s*"Off"\]'
Test-Regex -Name 'Measured-move extensions support +-0.5x, +-1.0x, +-1.5x, and +-2.0x targets' -Text $codeOnly -Pattern '\+0\.5x[\s\S]*?\+1\.0x[\s\S]*?\+1\.5x[\s\S]*?\+2\.0x[\s\S]*?-0\.5x[\s\S]*?-1\.0x[\s\S]*?-1\.5x[\s\S]*?-2\.0x'
Test-Regex -Name 'Multi-session FIFO eviction cleans boxes, midlines, price labels, extension lines/labels, and signal labels' -Text $codeOnly -Pattern 'while\s+array\.size\(retainedDays\)\s*>\s*historyDays[\s\S]*?sessionBoxes[\s\S]*?sessionMidlines[\s\S]*?sessionPriceLabels[\s\S]*?sessionExtensionLines[\s\S]*?sessionExtensionLabels[\s\S]*?signalLabels'
Test-NoRegex -Name 'Per-bar loop does not mutate static box style attributes' -Text $codeOnly -Pattern 'box\.set_(border_color|border_width|bgcolor)\s*\('

# 8. Feature 4: Empirical Hit-Rate Tracker & Context Mini-HUD
Test-Regex -Name 'Empirical hit-rate tracker uses confirmed confirmation-candle highs and lows' -Text $codeOnly -Pattern 'statBreakoutSessions\s*\+=\s*1[\s\S]*?closedConfirmHigh\s*>=\s*halfTarget[\s\S]*?statHitHalfSessions\s*\+=\s*1[\s\S]*?closedConfirmHigh\s*>=\s*fullTarget[\s\S]*?statHitFullSessions\s*\+=\s*1'
Test-Regex -Name 'Mini-HUD table renders only on barstate.islast and clears when hidden' -Text $codeOnly -Pattern 'var\s+table\s+miniHudTable\s*=\s*table\.new[\s\S]*?if\s+barstate\.islast\s*\r?\n\s+if\s+not\s+showMiniHud\s*\r?\n\s+table\.clear\(miniHudTable'

# 9. Outputs and Alerts
$dataWindowPlotCount = [regex]::Matches($codeOnly, 'plot\s*\([^\r\n]*display\s*=\s*display\.data_window\)').Count
Test-Contract -Name 'Nine hidden Data Window plots expose ORB levels, extensions, ratio, RVOL, and regime code' -Condition ($dataWindowPlotCount -eq 9) -Detail "Found $dataWindowPlotCount"

$alertConditionCount = [regex]::Matches($codeOnly, 'alertcondition\s*\(').Count
Test-Contract -Name 'Six public alertcondition selectors cover primary breakouts, retests, and failed breakouts' -Condition ($alertConditionCount -eq 6) -Detail "Found $alertConditionCount"

$dynamicAlertCount = [regex]::Matches($codeOnly, '\balert\s*\([\s\S]*?freq\s*=\s*alert\.freq_once_per_bar\)').Count
Test-Contract -Name 'All six dynamic alert() calls enforce alert.freq_once_per_bar' -Condition ($dynamicAlertCount -eq 6) -Detail "Found $dynamicAlertCount"

# 10. AST-coupled breakout operator extraction + mutation self-check + breakout/buffer fixtures
$parsedOperators = Get-PineBreakoutOperators -CodeWithoutComments $codeOnly
Test-Contract -Name 'Breakout comparison operators are parsed directly from Pine source' -Condition ($null -ne $parsedOperators)

if ($null -ne $parsedOperators) {
    Test-Contract -Name 'Pine source upper breakout requires strict > and preceding <=' -Condition (
        $parsedOperators.UpperCurrentOp -eq '>' -and $parsedOperators.UpperPreviousOp -eq '<='
    ) -Detail "Got $($parsedOperators.UpperCurrentOp) / $($parsedOperators.UpperPreviousOp)"

    Test-Contract -Name 'Pine source lower breakout requires strict < and preceding >=' -Condition (
        $parsedOperators.LowerCurrentOp -eq '<' -and $parsedOperators.LowerPreviousOp -eq '>='
    ) -Detail "Got $($parsedOperators.LowerCurrentOp) / $($parsedOperators.LowerPreviousOp)"

    $mutatedCode = $codeOnly -replace 'closedConfirmClose\s*>\s*upperTriggerLevel', 'closedConfirmClose >= upperTriggerLevel'
    $mutatedOperators = Get-PineBreakoutOperators -CodeWithoutComments $mutatedCode
    $mutatedBoundaryResult = Get-BreakoutDirection -Operators $mutatedOperators -CurrentClose 100 -PreviousClose 99 -RangeHigh 100 -RangeLow 90
    Test-Contract -Name 'Mutation check: boundary fixture detects >= regression in Pine source' -Condition ($mutatedBoundaryResult -ne 'None')

    $fixtureCases = @(
        @{ Name = 'Upper crossing without buffer'; Expected = 'Upper'; Arguments = @{ CurrentClose = 100.25; PreviousClose = 100.00; RangeHigh = 100; RangeLow = 90 } }
        @{ Name = 'Close equal to upper boundary'; Expected = 'None'; Arguments = @{ CurrentClose = 100.00; PreviousClose = 99.50; RangeHigh = 100; RangeLow = 90 } }
        @{ Name = '1-tick sweep filtered out by 0.50 displacement buffer'; Expected = 'None'; Arguments = @{ CurrentClose = 100.25; PreviousClose = 99.80; RangeHigh = 100; RangeLow = 90; Buffer = 0.50 } }
        @{ Name = 'Clean displacement clearing 0.50 buffer triggers Upper'; Expected = 'Upper'; Arguments = @{ CurrentClose = 100.75; PreviousClose = 100.25; RangeHigh = 100; RangeLow = 90; Buffer = 0.50 } }
        @{ Name = 'Lower crossing without buffer'; Expected = 'Lower'; Arguments = @{ CurrentClose = 89.75; PreviousClose = 90.00; RangeHigh = 100; RangeLow = 90 } }
        @{ Name = 'Close equal to lower boundary'; Expected = 'None'; Arguments = @{ CurrentClose = 90.00; PreviousClose = 90.50; RangeHigh = 100; RangeLow = 90 } }
        @{ Name = 'Low RVOL suppresses breakout when RVOL filter fails'; Expected = 'None'; Arguments = @{ CurrentClose = 101; PreviousClose = 99; RangeHigh = 100; RangeLow = 90; PassesRvolFilter = $false } }
        @{ Name = 'Visual-only mode suppresses breakout'; Expected = 'None'; Arguments = @{ CurrentClose = 101; PreviousClose = 99; RangeHigh = 100; RangeLow = 90; SignalsAvailable = $false } }
        @{ Name = 'Post-session candle suppresses breakout'; Expected = 'None'; Arguments = @{ CurrentClose = 101; PreviousClose = 99; RangeHigh = 100; RangeLow = 90; WithinSignalSession = $false } }
    )

    foreach ($fixture in $fixtureCases) {
        $arguments = $fixture.Arguments
        $actual = Get-BreakoutDirection -Operators $parsedOperators @arguments
        Test-Contract -Name "Breakout fixture: $($fixture.Name)" -Condition ($actual -eq $fixture.Expected) -Detail "Expected $($fixture.Expected), got $actual"
    }
}

# 11. Deterministic fixtures for Regime, Time-of-Day RVOL, Retest/Failed ORB, Hit-Rate, and Modes
Test-Contract -Name 'Regime fixture: Compressed at 0.60x and 0.65x threshold' -Condition (
    (Get-OrbRegimeClassification -RelativeRatio 0.60) -eq 'Compressed' -and
    (Get-OrbRegimeClassification -RelativeRatio 0.65) -eq 'Compressed'
)
Test-Contract -Name 'Regime fixture: Normal at 1.00x and during initial warmup' -Condition (
    (Get-OrbRegimeClassification -RelativeRatio 1.00) -eq 'Normal' -and
    (Get-OrbRegimeClassification -RelativeRatio $null) -eq 'Normal'
)
Test-Contract -Name 'Regime fixture: Extended at 1.40x and Pending before range closes' -Condition (
    (Get-OrbRegimeClassification -RelativeRatio 1.40) -eq 'Extended' -and
    (Get-OrbRegimeClassification -RangeIsAvailable $false -RelativeRatio 0.50) -eq 'Pending'
)

$rvolEvents = @(
    @{ Slot = 585; Volume = 1000 } # Day 1 09:45 -> NA (no baseline yet)
    @{ Slot = 590; Volume = 5000 } # Day 1 09:50 -> NA (different slot, does not contaminate 09:45!)
    @{ Slot = 585; Volume = 1500 } # Day 2 09:45 -> 1500 / 1000 = 1.50
    @{ Slot = 585; Volume = 2500 } # Day 3 09:45 -> 2500 / ((1000+1500)/2=1250) = 2.00 (evicts 1000 when Lookback=2)
    @{ Slot = 585; Volume = 2000 } # Day 4 09:45 -> 2000 / ((1500+2500)/2=2000) = 1.00
)
$rvolActual = Invoke-TimeOfDayRvolRingSimulation -Lookback 2 -Events $rvolEvents
Test-Contract -Name 'RVOL fixture: Time-of-Day ring buffer isolates slots and evicts out-of-sample' -Condition (
    $rvolActual -eq 'NA,NA,1.50,2.00,1.00'
) -Detail "Got $rvolActual"

# Retest + Failed Breakout simulation (ORB 90..100, Mid 95)
$retestAndFailCandles = @(
    @{ PrevClose = 99.0; High = 102.0; Low = 98.5; Close = 101.5 } # Bar 1: UpperBO
    @{ PrevClose = 101.5; High = 103.0; Low = 100.4; Close = 102.2 } # Bar 2: Pullback to 100.4 (<= 101.0 retest tol, >= 95 mid), closes 102.2 -> UpperRT!
    @{ PrevClose = 102.2; High = 102.5; Low = 100.2; Close = 101.8 } # Bar 3: Second touch in same leg -> None (no duplicate retest!)
    @{ PrevClose = 101.8; High = 102.0; Low = 98.0; Close = 98.5 }   # Bar 4: Closes back inside (<100) before reaching +1.0x (110) -> FailedUp!
    @{ PrevClose = 98.5; High = 99.2; Low = 97.0; Close = 97.5 }     # Bar 5: Already inside -> None (no duplicate failed alert!)
)
$retestAndFailActual = Invoke-SecondarySetupSimulation -RangeHigh 100 -RangeLow 90 -Candles $retestAndFailCandles
Test-Contract -Name 'Secondary setup fixture: Breakout -> single Retest -> single Failed Breakout trap' -Condition (
    $retestAndFailActual -eq 'UpperBO,UpperRT,None,FailedUp,None'
) -Detail "Got $retestAndFailActual"

# Full target achieved (+1.0x = 110) before late pullback -> must NOT fire FailedUp!
$targetReachedCandles = @(
    @{ PrevClose = 99.0; High = 103.0; Low = 99.0; Close = 102.0 } # Bar 1: UpperBO
    @{ PrevClose = 102.0; High = 110.5; Low = 102.0; Close = 109.0 } # Bar 2: Reaches +1.0x (110.5 >= 110)
    @{ PrevClose = 109.0; High = 109.0; Low = 98.0; Close = 98.8 }   # Bar 3: Re-enters range after paying +1.0x -> None!
)
$targetReachedActual = Invoke-SecondarySetupSimulation -RangeHigh 100 -RangeLow 90 -Candles $targetReachedCandles
Test-Contract -Name 'Secondary setup fixture: Breakout reaching +1.0x does not misclassify late pullback as Failed ORB' -Condition (
    $targetReachedActual -eq 'UpperBO,None,None'
) -Detail "Got $targetReachedActual"

# Outside-to-outside single-bar reversal -> fires LowerBO cleanly without co-firing FailedUp
$outsideReversalCandles = @(
    @{ PrevClose = 99.0; High = 102.0; Low = 99.0; Close = 101.0 } # Bar 1: UpperBO
    @{ PrevClose = 101.0; High = 101.5; Low = 88.0; Close = 88.5 } # Bar 2: Dumps straight below 90 -> LowerBO only!
)
$outsideReversalActual = Invoke-SecondarySetupSimulation -RangeHigh 100 -RangeLow 90 -Candles $outsideReversalCandles
Test-Contract -Name 'Secondary setup fixture: Full-range reversal candle fires LowerBO without co-firing FailedUp' -Condition (
    $outsideReversalActual -eq 'UpperBO,LowerBO'
) -Detail "Got $outsideReversalActual"

# Empirical Hit-Rate simulation across 3 sessions (ORB 90..100, +0.5x=105, +1.0x=110)
$hitRateSessions = @(
    @{
        RangeHigh = 100; RangeLow = 90
        Bars = @(
            @{ UpperBO = $true; LowerBO = $false; High = 103; Low = 99 }
            @{ UpperBO = $false; LowerBO = $false; High = 106; Low = 101 } # Hits +0.5x (105)
            @{ UpperBO = $false; LowerBO = $false; High = 111; Low = 105 } # Hits +1.0x (110)
        )
    }
    @{
        RangeHigh = 100; RangeLow = 90
        Bars = @(
            @{ UpperBO = $true; LowerBO = $false; High = 102; Low = 99 }
            @{ UpperBO = $false; LowerBO = $false; High = 105.5; Low = 100 } # Hits +0.5x only
            @{ UpperBO = $false; LowerBO = $false; High = 101; Low = 89.5 }  # Stopped at opposite border (<= 90)
            @{ UpperBO = $false; LowerBO = $false; High = 112; Low = 95 }    # Late rally after stop is NOT credited!
        )
    }
    @{
        RangeHigh = 100; RangeLow = 90
        Bars = @(
            @{ UpperBO = $true; LowerBO = $false; High = 101; Low = 99 }
            @{ UpperBO = $false; LowerBO = $false; High = 108; Low = 89.5 }  # Ambiguous single-bar whipsaw touching <=90 fails closed!
        )
    }
)
$hitRateActual = Invoke-EmpiricalHitRateSimulation -Sessions $hitRateSessions
Test-Contract -Name 'Empirical HUD fixture: Hit-rate counts +0.5x/+1.0x and fails closed on opposite-border stops' -Condition (
    $hitRateActual -eq 'N=3,Half=2,Full=1'
) -Detail "Got $hitRateActual"

# Signal frequency mode sequence fixtures
$chopSequence = @('Upper', 'Upper', 'Lower', 'Lower', 'NewDay', 'Lower', 'Upper')
Test-Contract -Name 'Signal mode fixture: Every confirmed crossing' -Condition (
    (Get-FilteredSignalSequence -Mode 'Every confirmed crossing' -RawEvents $chopSequence) -eq 'Upper,Upper,Lower,Lower,Lower,Upper'
)
Test-Contract -Name 'Signal mode fixture: First breakout per direction' -Condition (
    (Get-FilteredSignalSequence -Mode 'First breakout per direction' -RawEvents $chopSequence) -eq 'Upper,None,Lower,None,Lower,Upper'
)
Test-Contract -Name 'Signal mode fixture: First breakout of session' -Condition (
    (Get-FilteredSignalSequence -Mode 'First breakout of session' -RawEvents $chopSequence) -eq 'Upper,None,None,None,Lower,None'
)

# Chart context & configurable confirmation divisor mode fixtures
$modeFixtures = @(
    @{ Name = '5m confirm on 15s chart'; Expected = 'Full'; Arguments = @{ ChartIsStandard = $true; ChartIsIntraday = $true; ChartIsTick = $false; ChartSeconds = 15; ConfirmSeconds = 300 } }
    @{ Name = '5m confirm on 45s non-divisor chart'; Expected = 'VisualOnly'; Arguments = @{ ChartIsStandard = $true; ChartIsIntraday = $true; ChartIsTick = $false; ChartSeconds = 45; ConfirmSeconds = 300 } }
    @{ Name = '5m confirm on 1m chart'; Expected = 'Full'; Arguments = @{ ChartIsStandard = $true; ChartIsIntraday = $true; ChartIsTick = $false; ChartSeconds = 60; ConfirmSeconds = 300 } }
    @{ Name = '5m confirm on 3m non-divisor chart'; Expected = 'VisualOnly'; Arguments = @{ ChartIsStandard = $true; ChartIsIntraday = $true; ChartIsTick = $false; ChartSeconds = 180; ConfirmSeconds = 300 } }
    @{ Name = '3m confirm on 3m chart'; Expected = 'Full'; Arguments = @{ ChartIsStandard = $true; ChartIsIntraday = $true; ChartIsTick = $false; ChartSeconds = 180; ConfirmSeconds = 180 } }
    @{ Name = '3m confirm on 2m non-divisor chart'; Expected = 'VisualOnly'; Arguments = @{ ChartIsStandard = $true; ChartIsIntraday = $true; ChartIsTick = $false; ChartSeconds = 120; ConfirmSeconds = 180 } }
    @{ Name = '15m confirm on 15m chart'; Expected = 'Full'; Arguments = @{ ChartIsStandard = $true; ChartIsIntraday = $true; ChartIsTick = $false; ChartSeconds = 900; ConfirmSeconds = 900 } }
    @{ Name = '15m confirm on 5m divisor chart'; Expected = 'Full'; Arguments = @{ ChartIsStandard = $true; ChartIsIntraday = $true; ChartIsTick = $false; ChartSeconds = 300; ConfirmSeconds = 900 } }
    @{ Name = '5m confirm on 15m chart'; Expected = 'VisualOnly'; Arguments = @{ ChartIsStandard = $true; ChartIsIntraday = $true; ChartIsTick = $false; ChartSeconds = 900; ConfirmSeconds = 300 } }
    @{ Name = 'Daily chart'; Expected = 'Invalid'; Arguments = @{ ChartIsStandard = $true; ChartIsIntraday = $false; ChartIsTick = $false; ChartSeconds = 86400; ConfirmSeconds = 300 } }
    @{ Name = 'Tick chart'; Expected = 'Invalid'; Arguments = @{ ChartIsStandard = $true; ChartIsIntraday = $true; ChartIsTick = $true; ChartSeconds = 0; ConfirmSeconds = 300 } }
    @{ Name = 'Non-standard Heikin-Ashi chart'; Expected = 'Invalid'; Arguments = @{ ChartIsStandard = $false; ChartIsIntraday = $true; ChartIsTick = $false; ChartSeconds = 300; ConfirmSeconds = 300 } }
)

foreach ($fixture in $modeFixtures) {
    $arguments = $fixture.Arguments
    $actual = Get-ExpectedOrbMode @arguments
    Test-Contract -Name "Mode fixture: $($fixture.Name)" -Condition ($actual -eq $fixture.Expected) -Detail "Expected $($fixture.Expected), got $actual"
}

Test-Contract -Name 'Marker fixture: 5m chart places marker on 09:45 bar' -Condition (
    (Get-ExpectedMarkerTimestamp -ClosedConfirmOpenMs 945000 -PreviousHostBarOpenMs 945000) -eq 945000
)
Test-Contract -Name 'Marker fixture: 1m chart places marker on closing 09:49 sub-bar instead of 09:45' -Condition (
    (Get-ExpectedMarkerTimestamp -ClosedConfirmOpenMs 945000 -PreviousHostBarOpenMs 949000) -eq 949000
)

# 12. Repository documentation, hygiene, and normalized hash tracking
if (-not $SkipRepositoryChecks) {
    $selfScriptPath = Join-Path $scriptDirectory 'Invoke-StaticContracts.ps1'
    $selfBytes = [System.IO.File]::ReadAllBytes($selfScriptPath)
    $nonAsciiByte = $selfBytes | Where-Object { $_ -gt 127 } | Select-Object -First 1
    Test-Contract -Name 'Test runner script uses pure 7-bit ASCII for PS 5.1 BOM-less compatibility' -Condition ($null -eq $nonAsciiByte)

    $readmePath = Join-Path $repositoryRoot 'README.md'
    $changelogPath = Join-Path $repositoryRoot 'CHANGELOG.md'
    $gitattributesPath = Join-Path $repositoryRoot '.gitattributes'
    $licensePath = Join-Path $repositoryRoot 'LICENSE'
    $ciWorkflowPath = Join-Path $repositoryRoot '.github\workflows\ci.yml'

    $gitattributesText = if (Test-Path -LiteralPath $gitattributesPath -PathType Leaf) { [System.IO.File]::ReadAllText($gitattributesPath, $strictUtf8) } else { '' }
    $ciWorkflowText = if (Test-Path -LiteralPath $ciWorkflowPath -PathType Leaf) { [System.IO.File]::ReadAllText($ciWorkflowPath, $strictUtf8) } else { '' }
    $readmeText = if (Test-Path -LiteralPath $readmePath -PathType Leaf) { [System.IO.File]::ReadAllText($readmePath, $strictUtf8) } else { '' }
    $changelogText = if (Test-Path -LiteralPath $changelogPath -PathType Leaf) { [System.IO.File]::ReadAllText($changelogPath, $strictUtf8) } else { '' }

    Test-Contract -Name 'Repository defines .gitattributes for deterministic line endings' -Condition (
        $gitattributesText.Contains('*.pine text eol=lf')
    )
    Test-Contract -Name 'Repository includes a LICENSE file' -Condition (
        Test-Path -LiteralPath $licensePath -PathType Leaf
    )
    Test-Contract -Name 'Repository includes a CI workflow running static and temporal contracts' -Condition (
        $ciWorkflowText.Contains('Invoke-StaticContracts.ps1') -and
        $ciWorkflowText.Contains('Invoke-TemporalContracts.ps1')
    )
    Test-Contract -Name 'README documents v1.2.0 presets, regime, RVOL/retest/failed ORB, extensions, and Mini-HUD' -Condition (
        $readmeText.Contains('Relative ORB Width') -and
        $readmeText.Contains('Time-of-Day RVOL') -and
        $readmeText.Contains('Failed Breakout') -and
        $readmeText.Contains('Mini-HUD')
    )
    Test-Contract -Name 'README records the current executable-normalized SHA-256' -Condition (
        $readmeText.Contains($normalizedInfo.Sha256)
    ) -Detail "Current normalized SHA-256: $($normalizedInfo.Sha256) ($($normalizedInfo.Length) chars)"
    Test-Contract -Name 'README separates TradingView runtime evidence gates' -Condition (
        $readmeText.Contains('Pine v6 compilation in TradingView') -and
        $readmeText.Contains('Live server alert delivery')
    )
    Test-Contract -Name 'Changelog records version 1.2.0 matching Pine header' -Condition (
        $changelogText.Contains('## [1.2.0]')
    )
}

Write-Host ''
Write-Host "Executable-normalized SHA-256: $($normalizedInfo.Sha256) ($($normalizedInfo.Length) chars)"
Write-Host "Static contracts: $script:Passed passed, $script:Failed failed"

if ($script:Failed -gt 0) {
    exit 1
}
