<#
.SYNOPSIS
    Erstellt Generation-2-VMs (DC01, SRV01, CL01) für das Hyper-V-Testlabor.
.DESCRIPTION
    Legt standardmäßig einen Domain Controller (DC01), einen Member Server (SRV01) und einen
    Windows-11-Client (CL01) als Generation-2-VMs mit Dynamic Memory an.
    Unterstützt optional Differencing Disks (-ServerParentVhdx / -ClientParentVhdx) zum
    Sparen von SSD-Speicher sowie Secure Boot und vTPM für Windows 11.
.PARAMETER LabRootPath
    Basisverzeichnis für die VM-Konfigurationen und VHDX-Dateien.
.PARAMETER SwitchName
    Name des zuvor erstellten internen vSwitch.
.PARAMETER ServerParentVhdx
    Optionaler Pfad zu einer vorbereiteten Sysprep-Parent-VHDX für Windows Server (Differencing Disk).
.PARAMETER ClientParentVhdx
    Optionaler Pfad zu einer vorbereiteten Sysprep-Parent-VHDX für Windows 11 (Differencing Disk).
.EXAMPLE
    .\scripts\02-New-LabVMs.ps1 -WhatIf
.EXAMPLE
    .\scripts\02-New-LabVMs.ps1 -ServerParentVhdx 'C:\HyperV-Base\Base-Server2022.vhdx'
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$LabRootPath = 'C:\HyperV-Labs',

    [Parameter()]
    [string]$SwitchName = 'vSwitch-Lab-Internal',

    [Parameter()]
    [string]$ServerParentVhdx,

    [Parameter()]
    [string]$ClientParentVhdx
)

$ErrorActionPreference = 'Stop'

$vmDefinitions = @(
    [PSCustomObject]@{ Name = 'DC01';  Role = 'Server'; DiskSizeGB = 60; CpuCount = 2; EnableTpm = $false; ParentVhdx = $ServerParentVhdx }
    [PSCustomObject]@{ Name = 'SRV01'; Role = 'Server'; DiskSizeGB = 60; CpuCount = 2; EnableTpm = $false; ParentVhdx = $ServerParentVhdx }
    [PSCustomObject]@{ Name = 'CL01';  Role = 'Client'; DiskSizeGB = 60; CpuCount = 2; EnableTpm = $true;  ParentVhdx = $ClientParentVhdx }
)

try {
    foreach ($spec in $vmDefinitions) {
        if (Get-VM -Name $spec.Name -ErrorAction SilentlyContinue) {
            Write-Host "[INFO] VM '$($spec.Name)' existiert bereits – wird übersprungen." -ForegroundColor Yellow
            continue
        }

        $vmDir = Join-Path -Path $LabRootPath -ChildPath $spec.Name
        $vhdxPath = Join-Path -Path $vmDir -ChildPath "$($spec.Name)-OS.vhdx"

        if ($PSCmdlet.ShouldProcess($spec.Name, "Generation-2-VM unter $vmDir anlegen")) {
            New-Item -Path $vmDir -ItemType Directory -Force | Out-Null

            if ($spec.ParentVhdx -and (Test-Path -Path $spec.ParentVhdx)) {
                $vhdParams = @{
                    ParentPath   = $spec.ParentVhdx
                    Path         = $vhdxPath
                    Differencing = $true
                    ErrorAction  = 'Stop'
                }
                New-VHD @vhdParams | Out-Null

                $vmParams = @{
                    Name               = $spec.Name
                    Generation         = 2
                    MemoryStartupBytes = 2048MB
                    SwitchName         = $SwitchName
                    Path               = $vmDir
                    VHDPath            = $vhdxPath
                    ErrorAction        = 'Stop'
                }
                New-VM @vmParams | Out-Null
            }
            else {
                $vmParams = @{
                    Name               = $spec.Name
                    Generation         = 2
                    MemoryStartupBytes = 2048MB
                    SwitchName         = $SwitchName
                    Path               = $vmDir
                    NewVHDPath         = $vhdxPath
                    NewVHDSizeBytes    = ($spec.DiskSizeGB * 1GB)
                    ErrorAction        = 'Stop'
                }
                New-VM @vmParams | Out-Null
            }

            # Dynamic Memory & vCPU konfigurieren
            $memParams = @{
                VMName               = $spec.Name
                DynamicMemoryEnabled = $true
                MinimumBytes         = 1024MB
                StartupBytes         = 2048MB
                MaximumBytes         = 4096MB
            }
            Set-VMMemory @memParams
            Set-VMProcessor -VMName $spec.Name -Count $spec.CpuCount

            # Secure Boot & optional vTPM (Windows 11)
            Set-VMFirmware -VMName $spec.Name -EnableSecureBoot On
            if ($spec.EnableTpm) {
                Set-VMKeyProtector -VMName $spec.Name -NewLocalKeyProtector
                Enable-VMTPM -VMName $spec.Name
            }

            Write-Host "[OK] VM '$($spec.Name)' (Gen 2, Dynamic Memory, Secure Boot$(if ($spec.EnableTpm) { ', vTPM' })) erstellt." -ForegroundColor Green
        }
    }
}
catch {
    Write-Error "Fehler beim Erstellen der Labor-VMs: $($_.Exception.Message)"
    exit 1
}
