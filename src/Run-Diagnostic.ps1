# ============================================================
#  Run-Diagnostic.ps1
#  Main entry point — IEM Network Diagnostic Tool
#  Covers: Scenarios 1-6 across OSI Layers 1-7
# ============================================================

param(
    [string]$EdgeDeviceIP,
    [Alias('IEMHost')]
    [string]$IEHubHost   = "iehub.eu1.edge.siemens.cloud",
    [string]$IEMURL      = "",
    [string[]]$RequiredEndpoints = @(),
    [int]$QualitySampleCount = 10,
    [int]$NTPMaxSkewSeconds = 120,
    [int]$MaxPacketLossPercent = 20,
    [int]$MaxAvgLatencyMs = 200,
    [switch]$SkipSiemensDomainChecks,
    [string]$CustomDNSServer = ""
)

# ── Load Helpers module early so validation helpers are available ──
$ModulesPath = "$PSScriptRoot\Modules"
Import-Module "$ModulesPath\00-Helpers.psm1" -Force
Import-Module "$ModulesPath\08-CloudEndpoint.psm1" -Force -ErrorAction Stop

# ── Prompt for Edge Device IP if not supplied on the command line ──
while ([string]::IsNullOrWhiteSpace($EdgeDeviceIP) -or -not (Test-ValidIPv4 $EdgeDeviceIP)) {
    if (-not [string]::IsNullOrWhiteSpace($EdgeDeviceIP)) {
        Write-Host "[FAIL]  '$EdgeDeviceIP' is not a valid IPv4 address (each octet must be 0-255)." -ForegroundColor Red
    }
    $EdgeDeviceIP = Read-Host "Enter the Edge Device IP address (e.g., 192.0.2.100)"
}

$iemEndpoint = $null
if (-not $PSBoundParameters.ContainsKey('IEMURL')) {
    $IEMURL = Read-Host "Enter the IEM Cloud HTTPS URL (e.g., https://<iem_cloud_name>-<iehub_name>.iem.eu1.edge.siemens.cloud/; press Enter to skip)"
}
while (-not [string]::IsNullOrWhiteSpace($IEMURL)) {
    try {
        $iemEndpoint = ConvertTo-IEMCloudUri -Url $IEMURL.Trim()
        break
    } catch {
        if ($PSBoundParameters.ContainsKey('IEMURL')) { throw }
        Write-Warn $_.Exception.Message
        $IEMURL = Read-Host "Enter the IEM Cloud HTTPS URL (e.g., https://<iem_clould_name>-<iehub_name>.iem.eu1.edge.siemens.cloud/; press Enter to skip)"
    }
}

# ── Load remaining modules ───────────────────────────────────
Import-Module "$ModulesPath\01-Physical.psm1"    -Force
Import-Module "$ModulesPath\02-DataLink.psm1"    -Force
Import-Module "$ModulesPath\03-Network.psm1"     -Force
Import-Module "$ModulesPath\04-Transport.psm1"   -Force
Import-Module "$ModulesPath\05-Session.psm1"     -Force
Import-Module "$ModulesPath\07-Application.psm1" -Force

# ── Run all checks in OSI layer order ────────────────────────
$Report = @()

$effectiveRequiredEndpoints = @($IEHubHost) + $RequiredEndpoints

$Report += Invoke-PhysicalChecks
$Report += Invoke-DataLinkChecks    -EdgeDeviceIP $EdgeDeviceIP
$Report += Invoke-SessionChecks -EdgeDeviceIP $EdgeDeviceIP -LocalOnly

Write-Header "IE HUB - $IEHubHost"
$hubReport = @()
$hubReport += Invoke-NetworkChecks -EdgeDeviceIP $EdgeDeviceIP -IEMHost $IEHubHost -QualitySampleCount $QualitySampleCount -NTPMaxSkewSeconds $NTPMaxSkewSeconds -MaxPacketLossPercent $MaxPacketLossPercent -MaxAvgLatencyMs $MaxAvgLatencyMs -CustomDNSServer $CustomDNSServer
$hubReport += Invoke-TransportChecks -IEMHost $IEHubHost -RequiredEndpoints $effectiveRequiredEndpoints -SkipSiemensDomainChecks:$SkipSiemensDomainChecks
$hubReport += Invoke-ApplicationChecks -IEMHost $IEHubHost -IEMURL "https://$IEHubHost/home" -TargetName 'IE Hub'
foreach ($entry in $hubReport) {
    $entry.Check = "IE Hub / $($entry.Check)"
}
$Report += $hubReport

if ($null -ne $iemEndpoint) {
    $iemReport = @(Invoke-IEMCloudChecks -Endpoint $iemEndpoint)
    foreach ($entry in $iemReport) {
        $entry.Check = "IEM Cloud / $($entry.Check)"
    }
    $Report += $iemReport
} else {
    Write-Info 'No IEM Cloud URL supplied - skipping IEM Cloud checks'
    $Report += New-ReportEntry 'Application' 'IEM Cloud / Endpoint Checks' 'SKIP' 'No IEM Cloud URL supplied'
}

# ── Print final summary report ───────────────────────────────
$summaryBar = "=" * (Get-BannerWidth)
Write-Host "`n$summaryBar" -ForegroundColor Magenta
Write-Host "  DIAGNOSTIC REPORT SUMMARY"                 -ForegroundColor Magenta
Write-Host "$summaryBar"   -ForegroundColor Magenta


$Report | Format-Table -AutoSize -Wrap | Out-String | Write-Host

$passCount = @($Report | Where-Object { $_.Status -eq "PASS" }).Count
$warnCount = @($Report | Where-Object { $_.Status -eq "WARN" }).Count
$failCount = @($Report | Where-Object { $_.Status -eq "FAIL" }).Count
$skipCount = @($Report | Where-Object { $_.Status -eq "SKIP" }).Count

Write-Host ""
Write-Host "  Total Checks : $($Report.Count)" -ForegroundColor Cyan
Write-Host "  Passed       : $passCount"        -ForegroundColor Green
Write-Host "  Warnings     : $warnCount"        -ForegroundColor Yellow
Write-Host "  Failed       : $failCount"        -ForegroundColor Red
Write-Host "  Skipped      : $skipCount"        -ForegroundColor DarkGray
Write-Host ""

# ── Export to CSV ────────────────────────────────────────────
$timestamp  = Get-Date -Format "yyyyMMdd-HHmmss"
$ReportPath = "$PSScriptRoot\DiagnosticReport-$timestamp.csv"
$Report | Export-Csv -Path $ReportPath -NoTypeInformation
Write-Host "[INFO]  Report saved to: $ReportPath" -ForegroundColor Cyan 