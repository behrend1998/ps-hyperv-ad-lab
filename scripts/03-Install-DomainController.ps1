<#
.SYNOPSIS
    Konfiguriert DC01 als Active Directory Domain Controller inkl. DNS- und DHCP-Server.
.DESCRIPTION
    Wird direkt innerhalb der VM 'DC01' ausgeführt:
    - Phase 1 (Standard): Statische IP (.10), AD DS / DNS / DHCP installieren, neuen Forest erstellen.
    - Phase 2 (-ConfigureDhcp, nach Neustart): DHCP-Server in AD autorisieren & Scope .100-.200 anlegen.
.PARAMETER DomainName
    DNS-Name der neuen AD-Domäne (Standard: corp.local).
.PARAMETER DomainNetBios
    NetBIOS-Name der Domäne (Standard: CORP).
.PARAMETER DcIp
    Statische IPv4-Adresse des Domain Controllers (Standard: 192.168.10.10).
.PARAMETER GatewayIP
    Standardgateway im Labornetz (Standard: 192.168.10.1).
.PARAMETER ConfigureDhcp
    Führt Phase 2 aus (DHCP-Autorisierung & Scope-Erstellung nach dem DC-Neustart).
.EXAMPLE
    .\scripts\03-Install-DomainController.ps1
.EXAMPLE
    .\scripts\03-Install-DomainController.ps1 -ConfigureDhcp
#>

[CmdletBinding()]
param (
    [Parameter()]
    [string]$DomainName = 'corp.local',

    [Parameter()]
    [string]$DomainNetBios = 'CORP',

    [Parameter()]
    [string]$DcIp = '192.168.10.10',

    [Parameter()]
    [string]$GatewayIP = '192.168.10.1',

    [Parameter()]
    [switch]$ConfigureDhcp
)

$ErrorActionPreference = 'Stop'

try {
    if (-not $ConfigureDhcp) {
        # Phase 1: Statische IP & AD DS Forest
        $adapter = Get-NetAdapter | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1
        if (-not $adapter) {
            throw 'Kein aktiver Netzwerkadapter gefunden.'
        }

        if (-not (Get-NetIPAddress -InterfaceIndex $adapter.InterfaceIndex -IPAddress $DcIp -ErrorAction SilentlyContinue)) {
            $ipParams = @{
                InterfaceIndex = $adapter.InterfaceIndex
                IPAddress      = $DcIp
                PrefixLength   = 24
                DefaultGateway = $GatewayIP
            }
            New-NetIPAddress @ipParams | Out-Null
        }

        Set-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex -ServerAddresses '127.0.0.1'

        Write-Host '[1/2] Installiere Rollen AD-Domain-Services, DNS und DHCP...' -ForegroundColor Cyan
        $featureParams = @{
            Name                   = @('AD-Domain-Services', 'DNS', 'DHCP')
            IncludeManagementTools = $true
        }
        Install-WindowsFeature @featureParams | Out-Null

        Write-Host '[2/2] Erstelle neuen Active Directory Forest...' -ForegroundColor Cyan
        $safeModePwd = Read-Host -Prompt 'DSRM SafeModeAdministratorPassword eingeben' -AsSecureString

        $forestParams = @{
            DomainName                    = $DomainName
            DomainNetbiosName             = $DomainNetBios
            SafeModeAdministratorPassword = $safeModePwd
            InstallDns                    = $true
            Force                         = $true
        }
        Install-ADDSForest @forestParams
    }
    else {
        # Phase 2: Nach dem Neustart DHCP autorisieren & Scope anlegen
        Write-Host 'Autorisiere DHCP-Server im Active Directory...' -ForegroundColor Cyan
        Add-DhcpServerInDC -DnsName "$env:COMPUTERNAME.$DomainName" -IPAddress $DcIp

        $scopeParams = @{
            Name       = 'Corp-LAN'
            StartRange = '192.168.10.100'
            EndRange   = '192.168.10.200'
            SubnetMask = '255.255.255.0'
            State      = 'Active'
        }
        Add-DhcpServerv4Scope @scopeParams

        $optionParams = @{
            ScopeId   = '192.168.10.0'
            DnsDomain = $DomainName
            DnsServer = $DcIp
            Router    = $GatewayIP
        }
        Set-DhcpServerv4OptionValue @optionParams

        Write-Host '[OK] DHCP-Scope (192.168.10.100 - 192.168.10.200) aktiv.' -ForegroundColor Green
    }
}
catch {
    Write-Error "Fehler bei DC01-Konfiguration: $($_.Exception.Message)"
    exit 1
}
