<#
.SYNOPSIS
    Erstellt das isolierte Hyper-V-Labornetzwerk (interner vSwitch, Host-Gateway & Windows NAT).
.DESCRIPTION
    Konfiguriert einen internen Hyper-V vSwitch, weist dem virtuellen Host-Adapter die
    Gateway-IP 192.168.10.1/24 zu und aktiviert Windows NAT (New-NetNat), damit VMs
    isoliert vom Heimnetz bleiben und dennoch Internetzugang (z. B. für Updates) erhalten.
.PARAMETER SwitchName
    Name des internen Hyper-V vSwitch.
.PARAMETER GatewayIP
    IPv4-Adresse des virtuellen Host-Adapters (Standardgateway für alle Labor-VMs).
.PARAMETER PrefixLength
    Subnetz-Präfixlänge (Standard: 24 für /24).
.PARAMETER NatName
    Name der Windows-NAT-Regel.
.PARAMETER SubnetCidr
    Subnetz im CIDR-Format für Windows NAT (Standard: 192.168.10.0/24).
.EXAMPLE
    .\scripts\01-New-LabNetwork.ps1 -WhatIf
.EXAMPLE
    .\scripts\01-New-LabNetwork.ps1
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$SwitchName = 'vSwitch-Lab-Internal',

    [Parameter()]
    [string]$GatewayIP = '192.168.10.1',

    [Parameter()]
    [int]$PrefixLength = 24,

    [Parameter()]
    [string]$NatName = 'NAT-HyperV-Lab',

    [Parameter()]
    [string]$SubnetCidr = '192.168.10.0/24'
)

$ErrorActionPreference = 'Stop'

try {
    # 1. Internen vSwitch anlegen (idempotent)
    $existingSwitch = Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue
    if ($existingSwitch) {
        Write-Host "[INFO] vSwitch '$SwitchName' existiert bereits." -ForegroundColor Yellow
    }
    elseif ($PSCmdlet.ShouldProcess($SwitchName, 'Internen Hyper-V vSwitch erstellen')) {
        $switchParams = @{
            Name        = $SwitchName
            SwitchType  = 'Internal'
            ErrorAction = 'Stop'
        }
        New-VMSwitch @switchParams | Out-Null
        Write-Host "[OK] Interner vSwitch '$SwitchName' erstellt." -ForegroundColor Green
    }

    # 2. Virtuellen Host-Adapter mit Gateway-IP konfigurieren
    $adapterName = "vEthernet ($SwitchName)"
    $netAdapter = Get-NetAdapter -Name $adapterName -ErrorAction SilentlyContinue
    if ($netAdapter) {
        $existingIp = Get-NetIPAddress -InterfaceIndex $netAdapter.InterfaceIndex -IPAddress $GatewayIP -ErrorAction SilentlyContinue
        if ($existingIp) {
            Write-Host "[INFO] Gateway-IP $GatewayIP/$PrefixLength ist bereits auf '$adapterName' konfiguriert." -ForegroundColor Yellow
        }
        elseif ($PSCmdlet.ShouldProcess($adapterName, "IP-Adresse $GatewayIP/$PrefixLength zuweisen")) {
            $ipParams = @{
                InterfaceIndex = $netAdapter.InterfaceIndex
                IPAddress      = $GatewayIP
                PrefixLength   = $PrefixLength
                ErrorAction    = 'Stop'
            }
            New-NetIPAddress @ipParams | Out-Null
            Write-Host "[OK] Host-Gateway $GatewayIP/$PrefixLength auf '$adapterName' gesetzt." -ForegroundColor Green
        }
    }
    elseif (-not $WhatIfPreference) {
        throw "Virtueller Netzwerkadapter '$adapterName' wurde nicht gefunden."
    }

    # 3. Windows NAT aktivieren
    $existingNat = Get-NetNat -Name $NatName -ErrorAction SilentlyContinue
    if ($existingNat) {
        Write-Host "[INFO] Windows NAT '$NatName' existiert bereits." -ForegroundColor Yellow
    }
    elseif ($PSCmdlet.ShouldProcess($NatName, "Windows NAT für $SubnetCidr aktivieren")) {
        $natParams = @{
            Name                             = $NatName
            InternalIPInterfaceAddressPrefix = $SubnetCidr
            ErrorAction                      = 'Stop'
        }
        New-NetNat @natParams | Out-Null
        Write-Host "[OK] Windows NAT '$NatName' für $SubnetCidr aktiviert." -ForegroundColor Green
    }
}
catch {
    Write-Error "Fehler beim Einrichten des Labornetzwerks: $($_.Exception.Message)"
    exit 1
}
