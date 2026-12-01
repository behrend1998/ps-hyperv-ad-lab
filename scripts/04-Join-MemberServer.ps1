<#
.SYNOPSIS
    Konfiguriert einen Member Server (z. B. SRV01) mit statischer IP, DC-DNS und führt den Domain Join aus.
.DESCRIPTION
    Setzt die statische IPv4-Adresse (.20), konfiguriert den primären DNS strikt auf den
    Domain Controller (192.168.10.10) und nimmt den Server anschließend in die Domäne auf.
.PARAMETER ComputerName
    Ziel-Hostname des Member Servers (Standard: SRV01).
.PARAMETER IpAddress
    Statische IPv4-Adresse (Standard: 192.168.10.20).
.PARAMETER GatewayIP
    Standardgateway im Labornetz (Standard: 192.168.10.1).
.PARAMETER DnsServerIp
    IPv4-Adresse des Domain Controllers (Standard: 192.168.10.10).
.PARAMETER DomainName
    DNS-Name der AD-Domäne (Standard: corp.local).
.EXAMPLE
    .\scripts\04-Join-MemberServer.ps1
#>

[CmdletBinding()]
param (
    [Parameter()]
    [string]$ComputerName = 'SRV01',

    [Parameter()]
    [string]$IpAddress = '192.168.10.20',

    [Parameter()]
    [string]$GatewayIP = '192.168.10.1',

    [Parameter()]
    [string]$DnsServerIp = '192.168.10.10',

    [Parameter()]
    [string]$DomainName = 'corp.local'
)

$ErrorActionPreference = 'Stop'

try {
    $adapter = Get-NetAdapter | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1
    if (-not $adapter) {
        throw 'Kein aktiver Netzwerkadapter gefunden.'
    }

    if (-not (Get-NetIPAddress -InterfaceIndex $adapter.InterfaceIndex -IPAddress $IpAddress -ErrorAction SilentlyContinue)) {
        $ipParams = @{
            InterfaceIndex = $adapter.InterfaceIndex
            IPAddress      = $IpAddress
            PrefixLength   = 24
            DefaultGateway = $GatewayIP
        }
        New-NetIPAddress @ipParams | Out-Null
    }

    # Primärer DNS muss strikt auf DC01 zeigen (niemals 127.0.0.1 oder externer Router)
    Set-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex -ServerAddresses $DnsServerIp

    Write-Host "Prüfe Erreichbarkeit von DC01 ($DnsServerIp)..." -ForegroundColor Cyan
    if (-not (Test-Connection -ComputerName $DnsServerIp -Count 2 -Quiet)) {
        throw "Domain Controller $DnsServerIp ist nicht erreichbar."
    }

    $cred = Get-Credential -UserName "CORP\Administrator" -Message "Domänen-Administrator für Join in '$DomainName' eingeben"
    $joinParams = @{
        DomainName = $DomainName
        NewName    = $ComputerName
        Credential = $cred
        Restart    = $true
    }
    Add-Computer @joinParams
}
catch {
    Write-Error "Fehler beim Member-Server-Join: $($_.Exception.Message)"
    exit 1
}
