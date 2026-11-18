# ============================================================
#  05-Session.psm1
#  Layer 5 - Session Layer Checks
#  Covers: Scenario 5 - End-to-End Connectivity Awareness
#  Infers Edge Device <-> IEM Cloud status from connectivity
# ============================================================

function Invoke-SessionChecks {
    param(
        [string]$EdgeDeviceIP,
        [string]$IEMHost,
        [switch]$LocalOnly
    )

    $Results = @()

    Write-Header "LAYER 5 - SESSION LAYER (END-TO-END)"

    # -- Check 5.1 - Engineer Device -> Edge Device ----------
    # Scenario 5 - Verify engineer laptop can reach Edge Device locally
    Write-Check "Verifying engineer device can reach Edge Device ($EdgeDeviceIP)..."

    $pingEdge = Test-Connection -ComputerName $EdgeDeviceIP -Count 3 -Quiet -ErrorAction SilentlyContinue

    if ($pingEdge) {
        Write-Pass "Edge Device ($EdgeDeviceIP) is reachable from this machine"
        $Results += New-ReportEntry "Session" "Engineer -> Edge Device" "PASS" "Edge Device responding to ICMP"
    } else {
        Write-Fail "Edge Device ($EdgeDeviceIP) is NOT reachable from this machine" -Suggestion "Verify the Edge Device IP address is correct, check power/cabling, confirm the device is on the same network or routable path, and review Layer 2/3 results above for routing details."
        $Results += New-ReportEntry "Session" "Engineer -> Edge Device" "FAIL" "Edge Device not responding"
        Write-Warn "Cannot reach Edge Device locally - verify IP address and check Layer 2/3 results above"
    }

    if ($LocalOnly) { return $Results }

    # -- Check 5.2 - Edge Device -> IEM Cloud (Inferred) -----
    # Scenario 5 - Infer Edge Device connectivity to IEM Cloud
    # We cannot directly test from the Edge Device, so we infer:
    # If THIS machine can reach IEM Cloud on required ports, the path exists.
    # If Edge Device is also reachable locally, we infer it likely shares the same path.
    Write-Check "Inferring Edge Device -> IEM Cloud connectivity..."

    $httpsReach = Test-NetConnection -ComputerName $IEMHost -Port 443 -WarningAction SilentlyContinue
    $cloudReachable = $httpsReach.TcpTestSucceeded

    if ($pingEdge -and $cloudReachable) {
        Write-Pass "Both Edge Device and IEM Cloud reachable - Edge->Cloud path likely functional"
        $Results += New-ReportEntry "Session" "Edge -> IEM Cloud Inferred" "PASS" "Local path + HTTPS 443 confirmed open"
    } elseif (-not $pingEdge -and $cloudReachable) {
        Write-Warn "IEM Cloud reachable from engineer device but Edge Device unreachable locally - cannot confirm Edge->Cloud"
        $Results += New-ReportEntry "Session" "Edge -> IEM Cloud Inferred" "WARN" "Cloud reachable but Edge Device not reachable locally"
    } elseif ($pingEdge -and -not $cloudReachable) {
        Write-Fail "Edge Device reachable locally but IEM Cloud ports blocked - Edge->Cloud likely FAILING" -Suggestion "Check firewall/proxy rules blocking outbound access to IEM Cloud."
        $Results += New-ReportEntry "Session" "Edge -> IEM Cloud Inferred" "FAIL" "Edge reachable but cloud ports blocked"
    } else {
        Write-Fail "Neither Edge Device nor IEM Cloud reachable - end-to-end path broken" -Suggestion "Check local network connectivity, cabling, and firewall settings."
        $Results += New-ReportEntry "Session" "Edge -> IEM Cloud Inferred" "FAIL" "Both Edge and Cloud unreachable"
    }

    # -- Check 5.3 - IEM Cloud Registration (Inferred) -------
    # Scenario 5 - Infer if IEM Cloud shows Edge Device as online
    # We infer registration likelihood based on HTTPS response from IEM Cloud
    Write-Check "Inferring IEM Cloud registration status (via HTTPS response)..."

    try {
        $response = Invoke-WebRequest -Uri "https://$IEMHost" `
                                      -UseBasicParsing `
                                      -TimeoutSec 10 `
                                      -ErrorAction Stop

        if ($response.StatusCode -lt 500) {
            Write-Pass "IEM Cloud endpoint responding (HTTP $($response.StatusCode)) - cloud is reachable for registration"
            $Results += New-ReportEntry "Session" "IEM Cloud Reachable for Registration" "PASS" "HTTP $($response.StatusCode)"
        } else {
            Write-Fail "IEM Cloud returned server error HTTP $($response.StatusCode) - cloud may be degraded" -Suggestion "Retry later; if it persists, contact IEM Cloud support."
            $Results += New-ReportEntry "Session" "IEM Cloud Reachable for Registration" "FAIL" "HTTP $($response.StatusCode)"
        }
    } catch {
        $statusCode = $_.Exception.Response.StatusCode.Value__
        if ($statusCode -ge 400 -and $statusCode -lt 500) {
            Write-Warn "IEM Cloud reachable but returned HTTP $statusCode - cloud up, auth/registration may be needed"
            $Results += New-ReportEntry "Session" "IEM Cloud Reachable for Registration" "WARN" "HTTP $statusCode - auth required"
        } else {
            Write-Fail "Cannot reach IEM Cloud for registration check: $($_.Exception.Message)" -Suggestion "Check DNS, firewall, and proxy settings for outbound HTTPS access."
            $Results += New-ReportEntry "Session" "IEM Cloud Reachable for Registration" "FAIL" "$($_.Exception.Message)"
        }
    }

    return $Results
}

Export-ModuleMember -Function Invoke-SessionChecks