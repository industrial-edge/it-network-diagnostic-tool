function ConvertTo-IEMCloudUri {
    param([string]$Url)

    $endpoint = $null
    if (-not [Uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$endpoint) -or
        $endpoint.Scheme -ne 'https' -or
        [string]::IsNullOrWhiteSpace($endpoint.Host) -or
        -not [string]::IsNullOrEmpty($endpoint.UserInfo) -or
        -not [string]::IsNullOrEmpty($endpoint.Fragment)) {
        throw 'Enter an absolute HTTPS URL without credentials or a fragment (for example, https://iem.example.com).'
    }
    return $endpoint
}

function Invoke-IEMCloudChecks {
    param([Uri]$Endpoint)

    $results = @()
    Write-Header "IEM CLOUD - $($Endpoint.AbsoluteUri)"
    Write-Check "Resolving IEM Cloud hostname ($($Endpoint.DnsSafeHost))..."
    try {
        $addresses = [System.Net.Dns]::GetHostAddresses($Endpoint.DnsSafeHost)
        $results += New-ReportEntry 'Network' 'DNS Resolution' 'PASS' "$($Endpoint.DnsSafeHost) -> $($addresses[0].IPAddressToString)"
    } catch {
        $results += New-ReportEntry 'Network' 'DNS Resolution' 'FAIL' $_.Exception.Message
    }

    Write-Check "Testing TCP port $($Endpoint.Port) to $($Endpoint.DnsSafeHost)..."
    $connection = Test-NetConnection -ComputerName $Endpoint.DnsSafeHost -Port $Endpoint.Port -WarningAction SilentlyContinue
    if ($connection.TcpTestSucceeded) {
        $results += New-ReportEntry 'Transport' 'TCP Connectivity' 'PASS' "TCP $($Endpoint.Port) open to $($Endpoint.DnsSafeHost)"
    } else {
        $results += New-ReportEntry 'Transport' 'TCP Connectivity' 'FAIL' "TCP $($Endpoint.Port) connection failed to $($Endpoint.DnsSafeHost)"
    }

    $results += Invoke-ApplicationChecks -IEMHost $Endpoint.DnsSafeHost -IEMURL $Endpoint.AbsoluteUri -HTTPSPort $Endpoint.Port -TargetName 'IEM Cloud'
    return $results
}

Export-ModuleMember -Function ConvertTo-IEMCloudUri, Invoke-IEMCloudChecks