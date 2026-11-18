# ============================================================
#  04-Transport.psm1
#  Layer 4 - Transport Layer Checks 
# ============================================================

# ── Known Siemens Industrial Edge Hub (IEH) domains ─────────
$script:IEM_IEHDomains = @(
    "portal.eu1.edge.siemens.cloud",
    "portalhub.eu1.edge.siemens.cloud",
    "portal-relay.eu1.edge.siemens.cloud",
    "portalauth.eu1.edge.siemens.cloud",
    "artifacts.eu1.edge.siemens.cloud",
    "oss.eu1.edge.siemens.cloud",
    "applications.eu1.edge.siemens.cloud",
    "products.eu1.edge.siemens.cloud",
    "cr.eu1.edge.siemens.cloud",
    "prod-eu-central-1-starport-layer-bucket.s3.eu-central-1.amazonaws.com",
    "iehub.eu1.edge.siemens.cloud",
    "repo.portal.eu1.edge.siemens.cloud",
    "license.eu1.edge.siemens.cloud"
)

# Required for communication from the engineer's browser to the IE Hub.
$script:BrowserIEHDomains = @(
    "iehub.eu1.edge.siemens.cloud",
    "artifacts.eu1.edge.siemens.cloud",
    "oss.eu1.edge.siemens.cloud",
    "upload.applications.eu1.edge.siemens.cloud",
    "applications.eu1.edge.siemens.cloud",
    "upload.products.eu1.edge.siemens.cloud",
    "products.eu1.edge.siemens.cloud"
)

# ── Shared helper: DNS-resolve + TCP-port-test a list of hostnames ──
function Test-EndpointGroup {
    param(
        [string[]]$EndpointList,
        [int]$Port = 443
    )

    $failures = @()
    foreach ($target in $EndpointList) {
        $targetHost = $target.Trim().ToLowerInvariant()

        try {
            [System.Net.Dns]::GetHostAddresses($targetHost) | Out-Null
        } catch {
            $failures += "$targetHost (DNS resolution failed)"
            continue
        }

        $portTest = Test-NetConnection -ComputerName $targetHost -Port $Port -WarningAction SilentlyContinue
        if (-not $portTest.TcpTestSucceeded) {
            $failures += "$targetHost`:$Port blocked"
        }
    }
    return $failures
}

function Invoke-TransportChecks {
    param(
        [string]$IEMHost,
        [int]$HTTPSPort = 443,
        [string[]]$RequiredEndpoints = @(),
        [switch]$SkipSiemensDomainChecks
    )

    $Results = @()

    Write-Header "LAYER 4 - TRANSPORT LAYER"

    # -- Check 4.1 - Port 443 (HTTPS) ------------------------
    Write-Check "Testing TCP Port 443 (HTTPS) to $IEMHost..."

    $port443 = Test-NetConnection -ComputerName $IEMHost -Port $HTTPSPort -WarningAction SilentlyContinue

    if ($port443.TcpTestSucceeded) {
        Write-Pass "Port 443 (HTTPS) OPEN to $IEMHost"
        $Results += New-ReportEntry "Transport" "Port 443 HTTPS" "PASS" "TCP 443 open to $IEMHost"
    } else {
        Write-Fail "Port 443 (HTTPS) BLOCKED to $IEMHost" -Suggestion "Allow outbound TCP 443 to $IEMHost in the firewall/proxy."
        $Results += New-ReportEntry "Transport" "Port 443 HTTPS" "FAIL" "TCP 443 blocked to $IEMHost"
    }

    # -- Check 4.2 - Proxy Detection -------------------------
    Write-Check "Checking for system proxy settings..."

    $proxy = (Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings" `
              -ErrorAction SilentlyContinue)

    if ($proxy.ProxyEnable -eq 1) {
        Write-Warn "Proxy ENABLED: $($proxy.ProxyServer)"
        $Results += New-ReportEntry "Transport" "Proxy Detection" "WARN" "Proxy: $($proxy.ProxyServer)"
    } else {
        Write-Pass "No system proxy detected"
        $Results += New-ReportEntry "Transport" "Proxy Detection" "PASS" "No proxy configured"
    }

    # -- Check 4.3 - Endpoint Allowlist Validation ----------
    Write-Check "Validating required endpoint reachability (allowlist check)..."

    $targets = @($RequiredEndpoints | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    $failures = Test-EndpointGroup -EndpointList $targets -Port $HTTPSPort

    if ($failures.Count -eq 0) {
        Write-Pass "All required endpoints are reachable"
        $Results += New-ReportEntry "Transport" "Endpoint Allowlist Validation" "PASS" "$($targets.Count) endpoint(s) validated"
    } else {
        Write-Fail "Endpoint allowlist validation failed: $($failures -join '; ')" -Suggestion "Add the failed endpoint(s) to the firewall/proxy allowlist."
        $Results += New-ReportEntry "Transport" "Endpoint Allowlist Validation" "FAIL" "$($failures -join '; ')"
    }

    # -- Check 4.4 - Siemens IEM -> IE Hub Domain Allowlist --
    if (-not $SkipSiemensDomainChecks) {
        Write-Check "Validating IEM -> IE Hub required domain allowlist..."

        $iemIehFailures = Test-EndpointGroup -EndpointList $script:IEM_IEHDomains -Port $HTTPSPort

        if ($iemIehFailures.Count -eq 0) {
            Write-Pass "All IEM -> IE Hub domains are reachable ($($script:IEM_IEHDomains.Count) checked)"
            $Results += New-ReportEntry "Transport" "IEM->IEH Domain Allowlist" "PASS" "$($script:IEM_IEHDomains.Count) domain(s) validated"
        } else {
            Write-Fail "IEM -> IE Hub domain allowlist failed: $($iemIehFailures -join '; ')" -Suggestion "Allow-list these Industrial Edge Hub domains on the firewall/proxy between IEM and the internet."
            $Results += New-ReportEntry "Transport" "IEM->IEH Domain Allowlist" "FAIL" "$($iemIehFailures -join '; ')"
        }

        # -- Check 4.5 - Browser -> IE Hub Domain Allowlist --
        Write-Check "Validating Browser -> IE Hub required domain allowlist..."

        $browserIehFailures = Test-EndpointGroup -EndpointList $script:BrowserIEHDomains -Port $HTTPSPort

        if ($browserIehFailures.Count -eq 0) {
            Write-Pass "All Browser -> IE Hub domains are reachable ($($script:BrowserIEHDomains.Count) checked)"
            $Results += New-ReportEntry "Transport" "Browser->IEH Domain Allowlist" "PASS" "$($script:BrowserIEHDomains.Count) domain(s) validated"
        } else {
            Write-Fail "Browser -> IE Hub domain allowlist failed: $($browserIehFailures -join '; ')" -Suggestion "Allow-list these Industrial Edge Hub domains on the engineer's laptop firewall/proxy."
            $Results += New-ReportEntry "Transport" "Browser->IEH Domain Allowlist" "FAIL" "$($browserIehFailures -join '; ')"
        }
    }

    return $Results
}

Export-ModuleMember -Function Invoke-TransportChecks, Test-EndpointGroup