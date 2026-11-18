# ============================================================
#  03-Network.psm1
#  Layer 3 - Network Layer Checks
#  Covers: Scenario 1 (DHCP), Scenario 4 (Routing), Scenario 6 (No Internet)
# ============================================================

function Invoke-NetworkChecks {
    param(
        [string]$EdgeDeviceIP,
        [string]$IEMHost,
        [int]$QualitySampleCount = 10,
        [int]$NTPMaxSkewSeconds = 120,
        [int]$MaxPacketLossPercent = 20,
        [int]$MaxAvgLatencyMs = 200,
        [string]$CustomDNSServer = ""
    )

    $Results = @()

    Write-Header "LAYER 3 - NETWORK LAYER"

    # -- Check 3.1 - Valid IP (No APIPA) ---------------------
    # Scenario 1 — DHCP Failure
    Write-Check "Checking for valid IP Address (no APIPA)..."

    $allIPv4 = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                 Where-Object { $_.IPAddress -ne "127.0.0.1" } |
                 Select-Object -ExpandProperty IPAddress)

    $apipaAddresses = @($allIPv4 | Where-Object { $_ -like "169.254.*" })
    $validAddresses = @($allIPv4 | Where-Object { $_ -notlike "169.254.*" })

    if ($allIPv4.Count -eq 0) {
        Write-Fail "No IPv4 address found on this machine" -Suggestion "Check that a network adapter is connected and enabled."
        $Results += New-ReportEntry "Network" "Valid IP (No APIPA)" "FAIL" "No IPv4 address assigned"
        $localIP = $null
    } elseif ($validAddresses.Count -eq 0) {
        Write-Fail "APIPA address detected: $($apipaAddresses -join ', ') — DHCP likely failed" -Suggestion "Run 'ipconfig /release' then 'ipconfig /renew', or check the DHCP server."
        $Results += New-ReportEntry "Network" "Valid IP (No APIPA)" "FAIL" "APIPA: $($apipaAddresses -join ', ')"
        $localIP = $null
    } elseif ($apipaAddresses.Count -gt 0) {
        Write-Warn "Valid IP present ($($validAddresses[0])) but APIPA also detected on another adapter: $($apipaAddresses -join ', ')"
        $Results += New-ReportEntry "Network" "Valid IP (No APIPA)" "WARN" "Valid: $($validAddresses[0]); APIPA also present on another adapter: $($apipaAddresses -join ', ')"
        $localIP = $validAddresses[0]
    } else {
        Write-Pass "Valid IP Address: $($validAddresses[0])"
        $Results += New-ReportEntry "Network" "Valid IP (No APIPA)" "PASS" "IP: $($validAddresses[0])"
        $localIP = $validAddresses[0]
    }

    # -- Check 3.2 - Default Gateway Reachable ---------------
    # Scenario 4 — Routing / Gateway Misconfiguration
    Write-Check "Checking Default Gateway reachability..."

    $gateway = (Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue |
                Sort-Object RouteMetric |
                Select-Object -First 1).NextHop

    if ($null -eq $gateway -or $gateway -eq "0.0.0.0") {
        Write-Fail "No Default Gateway configured" -Suggestion "Configure a default gateway on this adapter or check DHCP settings."
        $Results += New-ReportEntry "Network" "Gateway Reachable" "FAIL" "No gateway found"
    } else {
        $gwPing = Test-Connection -ComputerName $gateway -Count 2 -Quiet -ErrorAction SilentlyContinue

        if (-not $gwPing) {
            Write-Fail "Gateway ($gateway) not responding to ping" -Suggestion "Verify the gateway device is powered on and check cabling/switch ports."
            $Results += New-ReportEntry "Network" "Gateway Reachable" "FAIL" "No ping from $gateway"
        } else {
            Write-Pass "Gateway ($gateway) is reachable"
            $Results += New-ReportEntry "Network" "Gateway Reachable" "PASS" "$gateway responding"
        }
    }

    # -- Check 3.3 - DNS Resolution of IEM Host --------------
    # Scenario 3 — DNS Resolution Failure
    Write-Check "Resolving IEM Cloud hostname ($IEMHost)..."

    $primaryDnsSuccess = $false
    try {
        $resolved = [System.Net.Dns]::GetHostAddresses($IEMHost)
        Write-Pass "Resolved: $IEMHost -> $($resolved[0].IPAddressToString)"
        $Results += New-ReportEntry "Network" "DNS Resolution" "PASS" "$IEMHost -> $($resolved[0].IPAddressToString)"
        $primaryDnsSuccess = $true
    } catch {
        Write-Fail "Cannot resolve: $IEMHost" -Suggestion "Check DNS server settings (ipconfig /all) and confirm the DNS server is reachable."
        $Results += New-ReportEntry "Network" "DNS Resolution" "FAIL" "Failed to resolve $IEMHost"
    }

    # -- Check 3.4 - Fallback DNS Resolution -----------------
    # Scenario 3 — DNS Resolution Failure (fallback comparison)
    Write-Check "Testing DNS resolution via fallback public DNS (8.8.8.8)..."

    try {
        $dnsResult = Resolve-DnsName -Name $IEMHost -Server "8.8.8.8" -ErrorAction Stop
        Write-Pass "Fallback DNS resolved: $IEMHost -> $($dnsResult[0].IPAddress)"
        $Results += New-ReportEntry "Network" "Fallback DNS Resolution" "PASS" "Via 8.8.8.8: $($dnsResult[0].IPAddress)"
    } catch {
        if ($primaryDnsSuccess) {
            # Primary DNS worked, so fallback failure is not critical (likely blocked by corporate firewall)
            Write-Warn "Fallback DNS (8.8.8.8) failed to resolve $IEMHost — likely blocked by corporate firewall (primary DNS working)"
            $Results += New-ReportEntry "Network" "Fallback DNS Resolution" "WARN" "8.8.8.8 blocked — primary DNS working"
        } else {
            # Primary DNS also failed, so this is a critical failure
            Write-Fail "Fallback DNS (8.8.8.8) also failed to resolve $IEMHost" -Suggestion "Check firewall/proxy rules that may block outbound DNS (UDP/TCP 53)."
            $Results += New-ReportEntry "Network" "Fallback DNS Resolution" "FAIL" "8.8.8.8 could not resolve $IEMHost"
            Write-Warn "Both primary and fallback DNS failed - DNS or firewall issue likely"
        }
    }

    # -- Check 3.5 - Custom DNS Server Resolution ------------
    # Scenario 3 — DNS Resolution Failure (test against a specific/internal DNS server)
    if ([string]::IsNullOrWhiteSpace($CustomDNSServer)) {
        Write-Info "No custom DNS server provided - skipping custom DNS server resolution test"
        $Results += New-ReportEntry "Network" "Custom DNS Server Resolution" "SKIP" "No -CustomDNSServer supplied"
    } else {
        Write-Check "Testing DNS resolution of $IEMHost via custom DNS server ($CustomDNSServer)..."

        try {
            $customDnsResult = Resolve-DnsName -Name $IEMHost -Server $CustomDNSServer -ErrorAction Stop
            Write-Pass "Custom DNS server resolved: $IEMHost -> $($customDnsResult[0].IPAddress)"
            $Results += New-ReportEntry "Network" "Custom DNS Server Resolution" "PASS" "Via ${CustomDNSServer}: $($customDnsResult[0].IPAddress)"
        } catch {
            Write-Fail "Custom DNS server ($CustomDNSServer) failed to resolve $IEMHost" -Suggestion "Verify the DNS server IP is correct, reachable, and configured to resolve public/allow-listed hostnames."
            $Results += New-ReportEntry "Network" "Custom DNS Server Resolution" "FAIL" "$CustomDNSServer could not resolve $IEMHost"
        }
    }

    # -- Check 3.6 - Routable IP Check -----------------------
    # Scenario 6 — No Internet Access / Private IP Without Gateway Connectivity
    Write-Check "Checking if local IP is privately or publicly routable..."

    if ($null -eq $localIP) {
        Write-Warn "No valid (non-APIPA) IP address available - skipping routable IP check"
        $Results += New-ReportEntry "Network" "Routable IP Check" "WARN" "No valid IP available (see Valid IP check above)"
    } else {
        $privateRanges = @(
            "^10\.",
            "^172\.(1[6-9]|2[0-9]|3[01])\.",
            "^192\.168\."
        )

        $isPrivate = $false
        foreach ($range in $privateRanges) {
            if ($localIP -match $range) { $isPrivate = $true; break }
        }

        if ($isPrivate) {
            Write-Warn "IP $localIP is in a private range — internet access depends on NAT at gateway"
            $Results += New-ReportEntry "Network" "Routable IP Check" "WARN" "$localIP is private — NAT required"
        } else {
            Write-Pass "IP $localIP appears to be publicly routable"
            $Results += New-ReportEntry "Network" "Routable IP Check" "PASS" "$localIP is public"
        }
    }

    # -- Check 3.7 - Gateway Internet Access -----------------
    # Scenario 6 — Verify gateway subnet has internet access
    Write-Check "Testing if gateway has internet access (TCP to 8.8.8.8:53)..."

    try {
        $tcpTest = Test-NetConnection -ComputerName "8.8.8.8" -Port 53 -WarningAction SilentlyContinue
        if ($tcpTest.TcpTestSucceeded) {
            Write-Pass "Gateway has internet access — TCP to 8.8.8.8:53 succeeded"
            $Results += New-ReportEntry "Network" "Gateway Internet Access" "PASS" "TCP 8.8.8.8:53 reachable"
        } else {
            Write-Warn "Cannot reach 8.8.8.8:53 — may be blocked by corporate firewall (common); verify internet access via HTTPS checks below"
            $Results += New-ReportEntry "Network" "Gateway Internet Access" "WARN" "TCP 8.8.8.8:53 unreachable — see HTTPS tests for actual internet connectivity"
        }
    } catch {
        Write-Fail "Internet access test failed: $($_.Exception.Message)" -Suggestion "Check network connectivity and firewall rules, then retry."
        $Results += New-ReportEntry "Network" "Gateway Internet Access" "FAIL" "$($_.Exception.Message)"
    }

    # -- Check 3.8 - VPN Route Conflict ----------------------
    Write-Check "Checking for VPN route conflicts to Edge Device ($EdgeDeviceIP)..."

    $vpnPattern = "vpn|anyconnect|wireguard|openvpn|globalprotect|forticlient|zscaler|tailscale"
    $vpnAdapters = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object {
        $_.Status -eq "Up" -and ($_.Name -match $vpnPattern -or $_.InterfaceDescription -match $vpnPattern)
    }

    if (-not $vpnAdapters -or $vpnAdapters.Count -eq 0) {
        Write-Pass "No active VPN adapters detected"
        $Results += New-ReportEntry "Network" "VPN Route Conflict" "PASS" "No active VPN adapters"
    } else {
        $routeAlias = $null
        if (Get-Command Find-NetRoute -ErrorAction SilentlyContinue) {
            try {
                $route = Find-NetRoute -RemoteIPAddress $EdgeDeviceIP -ErrorAction Stop | Select-Object -First 1
                $routeAlias = $route.InterfaceAlias
            } catch {
                $routeAlias = $null
            }
        }

        if ($routeAlias -and ($vpnAdapters.Name -contains $routeAlias)) {
            Write-Fail "Edge route uses VPN adapter ($routeAlias) - likely route conflict" -Suggestion "Disable the VPN or configure split-tunneling to exclude the Edge Device's subnet."
            $Results += New-ReportEntry "Network" "VPN Route Conflict" "FAIL" "Edge route via VPN adapter: $routeAlias"
        } elseif ($routeAlias) {
            Write-Warn "VPN adapter(s) active, but edge route uses $routeAlias - verify split tunneling"
            $Results += New-ReportEntry "Network" "VPN Route Conflict" "WARN" "Active VPN adapters: $($vpnAdapters.Name -join ', '); route via $routeAlias"
        } else {
            Write-Warn "VPN adapter(s) active - could not confirm route to edge"
            $Results += New-ReportEntry "Network" "VPN Route Conflict" "WARN" "Active VPN adapters: $($vpnAdapters.Name -join ', ')"
        }
    }

    # -- Check 3.9 - Time Synchronization (NTP) -------------
    Write-Check "Checking system time synchronization status..."

    $timeStatus = w32tm /query /status 2>$null
    if (-not $timeStatus) {
        Write-Warn "Unable to query Windows Time status"
        $Results += New-ReportEntry "Network" "Time Sync (NTP)" "WARN" "Unable to query w32tm status"
    } else {
        $sourceLine = $timeStatus | Select-String "Source:\s*(.+)"
        $timeSource = if ($sourceLine) { $sourceLine.Matches[0].Groups[1].Value.Trim() } else { "Unknown" }

        if ($timeSource -match "Local CMOS Clock|Free-running System Clock") {
            Write-Fail "System clock is not synchronized (source: $timeSource)" -Suggestion "Run 'w32tm /resync' or configure the Windows Time service with a valid NTP source."
            $Results += New-ReportEntry "Network" "Time Sync (NTP)" "FAIL" "Unsynchronized source: $timeSource"
        } else {
            $stripTarget = if ($timeSource -and $timeSource -ne "Unknown") { $timeSource } else { "time.windows.com" }
            $strip = w32tm /stripchart /computer:$stripTarget /samples:3 /dataonly 2>$null
            $offsetMatches = @($strip | Select-String ",\s*([+-]?\d+(?:\.\d+)?)s")

            if ($offsetMatches.Count -gt 0) {
                $offsets = @()
                foreach ($m in $offsetMatches) {
                    $offsets += [Math]::Abs([double]$m.Matches[0].Groups[1].Value)
                }
                $maxOffset = ($offsets | Measure-Object -Maximum).Maximum
                if ($maxOffset -gt $NTPMaxSkewSeconds) {
                    Write-Fail "Time skew too high: ${maxOffset}s (threshold ${NTPMaxSkewSeconds}s)" -Suggestion "Run 'w32tm /resync' to force a time sync, or check the configured NTP source."
                    $Results += New-ReportEntry "Network" "Time Sync (NTP)" "FAIL" "Source: $timeSource, max offset: ${maxOffset}s"
                } else {
                    Write-Pass "Time synchronized via $timeSource (max offset ${maxOffset}s)"
                    $Results += New-ReportEntry "Network" "Time Sync (NTP)" "PASS" "Source: $timeSource, max offset: ${maxOffset}s"
                }
            } else {
                Write-Warn "Time source is $timeSource, but offset could not be measured"
                $Results += New-ReportEntry "Network" "Time Sync (NTP)" "WARN" "Source: $timeSource, offset unavailable"
            }
        }
    }

    Write-Check "Measuring optional ICMP quality to $IEMHost ($QualitySampleCount samples)..."

    $pingSamples = @(Test-Connection -ComputerName $IEMHost -Count $QualitySampleCount -ErrorAction SilentlyContinue)
    $received = $pingSamples.Count
    $sent = $QualitySampleCount

    if ($received -eq 0) {
        Write-Info "Skipping ICMP quality measurement: no replies from $IEMHost. This does not indicate an HTTPS failure; see TCP/HTTPS checks."
        $Results += New-ReportEntry "Network" "ICMP Quality (Optional)" "SKIP" "No ICMP replies from $IEMHost; latency and packet loss could not be assessed. This does not indicate an HTTPS failure; see TCP/HTTPS checks."
    } else {
        $lossPct = [Math]::Round((($sent - $received) * 100.0) / $sent, 1)
        $latencies = @($pingSamples | ForEach-Object { [double]$_.ResponseTime })
        $avgLatency = [Math]::Round((($latencies | Measure-Object -Average).Average), 1)

        $jitter = 0.0
        if ($latencies.Count -gt 1) {
            $deltas = @()
            for ($i = 1; $i -lt $latencies.Count; $i++) {
                $deltas += [Math]::Abs($latencies[$i] - $latencies[$i - 1])
            }
            $jitter = [Math]::Round((($deltas | Measure-Object -Average).Average), 1)
        }

        if ($lossPct -gt $MaxPacketLossPercent -or $avgLatency -gt $MaxAvgLatencyMs) {
            Write-Warn "ICMP quality degraded: loss ${lossPct}% avg ${avgLatency}ms jitter ${jitter}ms. See TCP/HTTPS checks for application connectivity."
            $Results += New-ReportEntry "Network" "ICMP Quality (Optional)" "WARN" "ICMP Loss=${lossPct}% Avg=${avgLatency}ms Jitter=${jitter}ms; see TCP/HTTPS checks for application connectivity."
        } else {
            Write-Pass "ICMP quality OK: loss ${lossPct}% avg ${avgLatency}ms jitter ${jitter}ms"
            $Results += New-ReportEntry "Network" "ICMP Quality (Optional)" "PASS" "ICMP Loss=${lossPct}% Avg=${avgLatency}ms Jitter=${jitter}ms"
        }
    }

    return $Results
}

Export-ModuleMember -Function Invoke-NetworkChecks