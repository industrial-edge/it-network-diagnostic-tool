# ============================================================
#  02-DataLink.psm1
#  Layer 2 - Data Link Layer Checks
# ============================================================

function Invoke-DataLinkChecks {
    param([string]$EdgeDeviceIP)

    $Results = @()

    Write-Header "LAYER 2 - DATA LINK LAYER"

    $route = Get-NetRoute -AddressFamily IPv4 -DestinationPrefix "$EdgeDeviceIP/32" -ErrorAction SilentlyContinue |
             Sort-Object { $_.RouteMetric + $_.InterfaceMetric } |
             Select-Object -First 1

    if (-not $route) {
        $route = Get-NetRoute -AddressFamily IPv4 -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue |
                 Sort-Object { $_.RouteMetric + $_.InterfaceMetric } |
                 Select-Object -First 1
    }

    $isOnLink = $false
    if ($route) {
        $isOnLink = [string]::IsNullOrWhiteSpace($route.NextHop) -or $route.NextHop -eq "0.0.0.0"
    }

    # -- Check 2.1 - ARP to Edge Device ----------------------
    Write-Check "Checking ARP reachability to Edge Device ($EdgeDeviceIP)..."

    if (-not $isOnLink) {
        Write-Warn "Edge route is via gateway ($($route.NextHop)); direct ARP to edge is not expected"
        $Results += New-ReportEntry "Data Link" "ARP to Edge Device" "WARN" "Routed path via $($route.NextHop); ARP to edge not required"
    } else {
        arp -d * 2>$null
        Test-Connection -ComputerName $EdgeDeviceIP -Count 1 -Quiet -ErrorAction SilentlyContinue | Out-Null

        $arpLine = arp -a | Select-String -Pattern "\b$([regex]::Escape($EdgeDeviceIP))\b" | Select-Object -First 1
        $neighbor = Get-NetNeighbor -AddressFamily IPv4 -IPAddress $EdgeDeviceIP -ErrorAction SilentlyContinue |
                    Where-Object { $_.State -ne 'Unreachable' } |
                    Select-Object -First 1

        if ($arpLine -or $neighbor) {
            $arpDetail = if ($neighbor) {
                "Neighbor state: $($neighbor.State), LinkLayerAddress: $($neighbor.LinkLayerAddress)"
            } else {
                $arpLine.ToString().Trim()
            }

            Write-Pass "ARP entry found: $arpDetail"
            $Results += New-ReportEntry "Data Link" "ARP to Edge Device" "PASS" "$arpDetail"
        } else {
            Write-Fail "No ARP entry for Edge Device ($EdgeDeviceIP) on on-link route" -Suggestion "Confirm the Edge Device is powered on and connected to the same switch/network segment."
            $Results += New-ReportEntry "Data Link" "ARP to Edge Device" "FAIL" "No ARP entry for $EdgeDeviceIP on local segment"
        }
    }

    # -- Check 2.2 - Subnet Match ----------------------------
    Write-Check "Checking Laptop and Edge Device are on the same subnet..."

    $localIP = $null
    if ($route) {
        $localIP = Get-NetIPAddress -AddressFamily IPv4 -InterfaceIndex $route.InterfaceIndex -ErrorAction SilentlyContinue |
                   Where-Object { $_.IPAddress -notlike "169.*" -and $_.IPAddress -ne "127.0.0.1" } |
                   Select-Object -First 1
    }

    if (-not $localIP) {
        $localIP = Get-NetIPAddress -AddressFamily IPv4 |
                   Where-Object { $_.IPAddress -notlike "169.*" -and $_.IPAddress -ne "127.0.0.1" } |
                   Select-Object -First 1
    }

    if (-not $localIP) {
        Write-Fail "No suitable local IPv4 interface found for subnet evaluation" -Suggestion "Check that the adapter has a valid IPv4 address assigned (run ipconfig)."
        $Results += New-ReportEntry "Data Link" "Subnet Match" "FAIL" "No local IPv4 interface available"
        return $Results
    }

    $prefixLength = $localIP.PrefixLength
    $localIPStr   = $localIP.IPAddress

    $maskInt   = [Convert]::ToUInt32(("1" * $prefixLength + "0" * (32 - $prefixLength)), 2)
    $maskBytes = [System.BitConverter]::GetBytes($maskInt)
    [Array]::Reverse($maskBytes)

    $localBytes = ([System.Net.IPAddress]::Parse($localIPStr)).GetAddressBytes()
    $edgeBytes  = ([System.Net.IPAddress]::Parse($EdgeDeviceIP)).GetAddressBytes()

    $localNet = [System.Net.IPAddress]::new([byte[]]@(
                    ($localBytes[0] -band $maskBytes[0]),
                    ($localBytes[1] -band $maskBytes[1]),
                    ($localBytes[2] -band $maskBytes[2]),
                    ($localBytes[3] -band $maskBytes[3])
                ))

    $edgeNet  = [System.Net.IPAddress]::new([byte[]]@(
                    ($edgeBytes[0] -band $maskBytes[0]),
                    ($edgeBytes[1] -band $maskBytes[1]),
                    ($edgeBytes[2] -band $maskBytes[2]),
                    ($edgeBytes[3] -band $maskBytes[3])
                ))

    if (-not $isOnLink) {
        Write-Warn "Edge route uses gateway ($($route.NextHop)); same-subnet is not required"
        $Results += New-ReportEntry "Data Link" "Subnet Match" "WARN" "Routed path via gateway; same subnet not required"
    } elseif ($localNet.ToString() -eq $edgeNet.ToString()) {
        Write-Pass "Same subnet - Laptop: $localIPStr | Edge: $EdgeDeviceIP | Network: $($localNet.ToString())"
        $Results += New-ReportEntry "Data Link" "Subnet Match" "PASS" "Both on $($localNet.ToString())"
    } else {
        Write-Fail "Subnet mismatch! Laptop: $localIPStr | Edge: $EdgeDeviceIP" -Suggestion "Move this machine to the Edge Device's subnet/VLAN or update its IP configuration."
        $Results += New-ReportEntry "Data Link" "Subnet Match" "FAIL" "Different subnets"
    }

    return $Results
}

Export-ModuleMember -Function Invoke-DataLinkChecks