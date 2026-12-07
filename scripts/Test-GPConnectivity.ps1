<#
.SYNOPSIS
  Client-side GlobalProtect portal checks: DNS, TCP 443, TLS handshake, certificate name and expiry.

.EXAMPLE
  .\Test-GPConnectivity.ps1 -Portal vpn.contoso.com
#>
param([Parameter(Mandatory)] [string] $Portal)

'== DNS =='
try { $ips = (Resolve-DnsName $Portal -Type A -ErrorAction Stop).IPAddress; "Resolves to: $($ips -join ', ')" }
catch { Write-Warning "DNS failed: $($_.Exception.Message)"; return }

'== TCP 443 =='
$tcp = Test-NetConnection $Portal -Port 443 -WarningAction SilentlyContinue
if (-not $tcp.TcpTestSucceeded) { Write-Warning 'TCP 443 blocked (ISP, proxy, local firewall, or VM network mode).'; return }
'TCP 443 open'

'== TLS handshake and certificate =='
$client = New-Object Net.Sockets.TcpClient($Portal, 443)
$ssl = New-Object Net.Security.SslStream($client.GetStream(), $false, { $true })
try {
    $ssl.AuthenticateAsClient($Portal)
    $cert = New-Object Security.Cryptography.X509Certificates.X509Certificate2($ssl.RemoteCertificate)
    $san  = ($cert.Extensions | Where-Object { $_.Oid.FriendlyName -eq 'Subject Alternative Name' }).Format($false)
    [pscustomobject]@{
        Protocol   = $ssl.SslProtocol
        Subject    = $cert.Subject
        SAN        = $san
        Issuer     = $cert.Issuer
        NotAfter   = $cert.NotAfter
        DaysLeft   = [int]($cert.NotAfter - (Get-Date)).TotalDays
        NameMatch  = ($san -match [regex]::Escape($Portal)) -or ($cert.Subject -match [regex]::Escape($Portal))
        ChainValid = (New-Object Security.Cryptography.X509Certificates.X509Chain).Build($cert)
    } | Format-List
} catch { Write-Warning "TLS failed: $($_.Exception.Message) (proxy interception or wrong cert)" }
finally { $ssl.Dispose(); $client.Dispose() }
