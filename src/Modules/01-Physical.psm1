# ============================================================
#  01-Physical.psm1
#  Layer 1 - Physical Layer Checks 
# ============================================================

function Invoke-PhysicalChecks {
    $Results = @()

    Write-Header "LAYER 1 - PHYSICAL LAYER"

    # -- Check 1.1 - Active NIC ------------------------------
    Write-Check "Checking active Network Adapters..."

    $activeAdapters = @(Get-NetAdapter | Where-Object { $_.Status -eq "Up" })

    if ($activeAdapters.Count -eq 0) {
        Write-Fail "No active Network Adapters found" -Suggestion "Enable Wi-Fi or plug in an Ethernet cable, then retry."
        $Results += New-ReportEntry "Physical" "Active NIC" "FAIL" "No active NICs detected"
    } else {
        Write-Pass "Active NIC(s): $($activeAdapters.Name -join ', ')"
        $Results += New-ReportEntry "Physical" "Active NIC" "PASS" "$($activeAdapters.Count) active NIC(s)"
    }

    # -- Check 1.2 - Link Detected ---------------------------
    Write-Check "Checking Physical Link State..."

    $linkedAdapters = @($activeAdapters | Where-Object { $_.MediaConnectionState -eq "Connected" })

    if ($linkedAdapters.Count -eq 0) {
        Write-Fail "No physical link detected on any NIC" -Suggestion "Reseat the network cable or reconnect to Wi-Fi, then retry."
        $Results += New-ReportEntry "Physical" "Link Detected" "FAIL" "No NIC in connected state"
    } else {
        Write-Pass "Link active on: $($linkedAdapters.Name -join ', ')"
        $Results += New-ReportEntry "Physical" "Link Detected" "PASS" "Link on $($linkedAdapters.Count) adapter(s)"
    }

    return $Results
}

Export-ModuleMember -Function Invoke-PhysicalChecks