# ============================================================
#  07-Application.psm1
#  Layer 7 - Application Layer Checks 
# ============================================================

function Invoke-ApplicationChecks {
    param(
        [string]$IEMHost,
        [string]$IEMURL,
        [int]$HTTPSPort = 443,
        [string]$TargetName = "IEM Cloud"
    )

    $Results = @()

    Write-Header "LAYER 7 - APPLICATION LAYER"

    # -- Check 7.1 - HTTPS Connectivity ----------------------
    Write-Check "Testing HTTPS connection to $TargetName ($IEMURL)..."

    try {
        $response = Invoke-WebRequest -Uri $IEMURL `
                                      -UseBasicParsing `
                                      -TimeoutSec 10 `
                                      -ErrorAction Stop

        Write-Pass "HTTPS OK - HTTP Status: $($response.StatusCode)"
        $Results += New-ReportEntry "Application" "HTTPS Connectivity" "PASS" "HTTP $($response.StatusCode)"
    } catch {
        $statusCode = $_.Exception.Response.StatusCode.Value__
        if ($statusCode -ge 400) {
            Write-Warn "HTTPS reachable but returned HTTP $statusCode - cloud reachable, may need auth"
            $Results += New-ReportEntry "Application" "HTTPS Connectivity" "WARN" "HTTP $statusCode - auth may be required"
        } else {
            Write-Fail "HTTPS failed: $($_.Exception.Message)" -Suggestion "Check DNS and outbound HTTPS/proxy access for the hostname reported in the error. The request to $IEMHost may redirect to an authentication service."
            $Results += New-ReportEntry "Application" "HTTPS Connectivity" "FAIL" "$($_.Exception.Message)"
        }
    }

    # -- Check 7.2 - TLS Certificate --------------------------
    Write-Check "Validating TLS Certificate for $IEMHost..."

    $cert = $null

    try {
        $tcpClient = New-Object System.Net.Sockets.TcpClient($IEMHost, $HTTPSPort)
        $sslStream = New-Object System.Net.Security.SslStream(
                        $tcpClient.GetStream(), $false, { param($s,$c,$ch,$e) return $true })
        $sslStream.AuthenticateAsClient($IEMHost)
        $cert     = $sslStream.RemoteCertificate
        $expiry   = [DateTime]::Parse($cert.GetExpirationDateString())
        $daysLeft = ($expiry - (Get-Date)).Days

        if ($daysLeft -lt 0) {
            Write-Fail "TLS Certificate EXPIRED: $expiry" -Suggestion "Contact the IEM Cloud administrator to renew the server's TLS certificate."
            $Results += New-ReportEntry "Application" "TLS Certificate" "FAIL" "Expired: $expiry"
        } elseif ($daysLeft -lt 30) {
            Write-Warn "TLS Certificate expires soon - $daysLeft days left ($expiry)"
            $Results += New-ReportEntry "Application" "TLS Certificate" "WARN" "Expires in $daysLeft days"
        } else {
            Write-Pass "TLS Certificate valid - Expires: $expiry ($daysLeft days left)"
            $Results += New-ReportEntry "Application" "TLS Certificate" "PASS" "Valid, expires $expiry"
        }

        $sslStream.Close()
        $tcpClient.Close()
    } catch {
        Write-Fail "TLS validation failed: $($_.Exception.Message)" -Suggestion "Check for TLS-inspecting proxies/firewalls that may be blocking the handshake."
        $Results += New-ReportEntry "Application" "TLS Certificate" "FAIL" "$($_.Exception.Message)"
    }

    # -- Check 7.3 - TLS Inspection Heuristic ----------------
    Write-Check "Checking for TLS inspection indicators..."

    if ($null -eq $cert) {
        Write-Warn "Skipping TLS inspection check because certificate was not collected"
        $Results += New-ReportEntry "Application" "TLS Inspection Heuristic" "WARN" "Certificate unavailable"
    } else {
        $issuer = $cert.Issuer
        $subject = $cert.Subject
        $issuerPattern = "zscaler|blue\s?coat|netskope|fortinet|palo\s?alto|checkpoint|proxy|inspection|corporate"
        $hasSuspiciousIssuer = $issuer -match $issuerPattern
        $looksLikeSiemensCloud = $subject -match "siemens\.cloud|edge\.siemens\.cloud"

        if ($hasSuspiciousIssuer -or -not $looksLikeSiemensCloud) {
            Write-Warn "Possible TLS inspection detected - validate proxy SSL inspection bypass"
            $Results += New-ReportEntry "Application" "TLS Inspection Heuristic" "WARN" "Issuer=$issuer; Subject=$subject"
        } else {
            Write-Pass "No obvious TLS inspection indicators detected"
            $Results += New-ReportEntry "Application" "TLS Inspection Heuristic" "PASS" "Issuer and subject look expected"
        }
    }

    return $Results
}

Export-ModuleMember -Function Invoke-ApplicationChecks