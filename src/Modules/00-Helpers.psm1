# ============================================================
#  00-Helpers.psm1
#  Shared helper functions used across all diagnostic modules
# ============================================================

# ── Colour palette ──────────────────────────────────────────
$script:ColourPass = "Green"
$script:ColourFail = "Red"
$script:ColourWarn = "Yellow"
$script:ColourInfo = "Cyan"
$script:ColourHead = "Magenta"
$script:WarningCount = 0

# ── Console output helpers ──────────────────────────────────
function Get-BannerWidth {
    $minWidth = 50
    $maxWidth = 120
    try {
        $width = $Host.UI.RawUI.WindowSize.Width
    } catch {
        $width = $minWidth
    }
    if ($width -lt $minWidth) { return $minWidth }
    if ($width -gt $maxWidth) { return $maxWidth }
    return $width
}

function Write-Header {
    param([string]$Title)
    $bar = "=" * (Get-BannerWidth)
    Write-Host "`n$bar" -ForegroundColor $script:ColourHead
    Write-Host "  $Title"                                     -ForegroundColor $script:ColourHead
    Write-Host "$bar"   -ForegroundColor $script:ColourHead
}

function Write-Check {
    param([string]$Message)
    Write-Host "`n[CHECK] $Message" -ForegroundColor $script:ColourInfo
}

function Write-Pass {
    param([string]$Message)
    Write-Host "[PASS]  $Message" -ForegroundColor $script:ColourPass
}

function Write-Fail {
    param(
        [string]$Message,
        [string]$Suggestion
    )
    Write-Host "[FAIL]  $Message" -ForegroundColor $script:ColourFail
    if ($Suggestion) {
        Write-Host "        -> Suggestion: $Suggestion" -ForegroundColor DarkYellow
    }
}

function Write-Warn {
    param([string]$Message)
    $script:WarningCount++
    Write-Host "[WARN]  $Message" -ForegroundColor $script:ColourWarn
}

function Get-WarningCount {
    return $script:WarningCount
}

function Write-Info {
    param([string]$Message)
    Write-Host "[INFO]  $Message" -ForegroundColor $script:ColourInfo
}

# ── Report entry builder ────────────────────────────────────
function New-ReportEntry {
    param(
        [string]$Layer,
        [string]$Check,
        [string]$Status,
        [string]$Detail
    )
    return [PSCustomObject]@{
        Layer  = $Layer
        Check  = $Check
        Status = $Status
        Detail = $Detail
    }
}

# ── Stop diagnostic with reason ─────────────────────────────
function Stop-Diagnostic {
    param([string]$Reason)
    Write-Host "`n[STOP]  Diagnostic halted: $Reason" -ForegroundColor $script:ColourFail
    exit 1
}

# ── Input validation helpers ────────────────────────────────
function Test-ValidIPv4 {
    param([string]$IPAddress)

    if ([string]::IsNullOrWhiteSpace($IPAddress)) { return $false }

    # Must be exactly 4 dot-separated groups of 1-3 digits...
    if ($IPAddress -notmatch '^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$') {
        return $false
    }

    # ...and each octet must be in the valid 0-255 range.
    foreach ($octet in $IPAddress.Split('.')) {
        if ([int]$octet -gt 255) { return $false }
    }

    return $true
}

Export-ModuleMember -Function Write-Header, Write-Check, Write-Pass, Write-Fail,
                               Write-Warn, Write-Info, New-ReportEntry, Stop-Diagnostic,
                               Get-WarningCount, Get-BannerWidth, Test-ValidIPv4