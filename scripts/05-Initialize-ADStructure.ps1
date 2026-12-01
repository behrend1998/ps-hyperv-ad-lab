<#
.SYNOPSIS
    Erstellt eine Best-Practice Active-Directory-Struktur (OUs, AGDLP-Gruppen, CSV-Benutzer & Basis-GPO).
.DESCRIPTION
    Idempotentes Skript für DC01:
    1. Legt die Basis-OU 'Corp' inkl. Unter-OUs (Users, Workstations, Servers, Groups, ServiceAccounts) mit Löschschutz an.
    2. Erstellt Sicherheitsgruppen nach dem AGDLP-Prinzip (GG_* -> DL_*).
    3. Importiert Test-Benutzer aus einer CSV-Datei und ordnet sie ihren Abteilungs-Gruppen zu.
    4. Legt eine Beispiel-GPO an und verknüpft sie mit OU=Workstations.
.PARAMETER CsvPath
    Pfad zur Benutzer-CSV-Datei (Standard: ..\config\users.example.csv).
.EXAMPLE
    .\scripts\05-Initialize-ADStructure.ps1 -WhatIf
.EXAMPLE
    .\scripts\05-Initialize-ADStructure.ps1
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$CsvPath
)

$ErrorActionPreference = 'Stop'

$scriptRoot = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
if (-not $CsvPath) {
    $CsvPath = [System.IO.Path]::GetFullPath((Join-Path -Path $scriptRoot -ChildPath '..\config\users.example.csv'))
}

try {
    Import-Module ActiveDirectory -ErrorAction Stop
    Import-Module GroupPolicy -ErrorAction Stop

    $domain = Get-ADDomain
    $domainDN = $domain.DistinguishedName
    $dnsRoot = $domain.DNSRoot
    $rootOU = "OU=Corp,$domainDN"

    # 1. Basis-OU-Hierarchie (mit Schutz vor versehentlichem Löschen)
    if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$rootOU'" -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($rootOU, 'Basis-OU erstellen')) {
            $ouParams = @{
                Name                            = 'Corp'
                Path                            = $domainDN
                ProtectedFromAccidentalDeletion = $true
            }
            New-ADOrganizationalUnit @ouParams
            Write-Host "[OK] Basis-OU '$rootOU' erstellt." -ForegroundColor Green
        }
    }

    foreach ($subName in @('Users', 'Workstations', 'Servers', 'Groups', 'ServiceAccounts')) {
        $subDN = "OU=$subName,$rootOU"
        if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$subDN'" -ErrorAction SilentlyContinue)) {
            if ($PSCmdlet.ShouldProcess($subDN, 'Unter-OU erstellen')) {
                $subParams = @{
                    Name                            = $subName
                    Path                            = $rootOU
                    ProtectedFromAccidentalDeletion = $true
                }
                New-ADOrganizationalUnit @subParams
                Write-Host "  -> Unter-OU '$subName' erstellt." -ForegroundColor Cyan
            }
        }
    }

    # 2. Sicherheitsgruppen nach AGDLP (Global -> DomainLocal)
    $groupsOU = "OU=Groups,$rootOU"
    $agdlpPairs = @(
        @{ Global = 'GG_IT_Admins';        DomainLocal = 'DL_Share_IT_RW' }
        @{ Global = 'GG_Vertrieb_Users';   DomainLocal = 'DL_Share_Vertrieb_RW' }
        @{ Global = 'GG_Verwaltung_Users'; DomainLocal = 'DL_Share_Verwaltung_RW' }
    )

    foreach ($pair in $agdlpPairs) {
        if (-not (Get-ADGroup -Filter "Name -eq '$($pair.Global)'" -ErrorAction SilentlyContinue)) {
            if ($PSCmdlet.ShouldProcess($pair.Global, 'Globale Sicherheitsgruppe erstellen')) {
                New-ADGroup -Name $pair.Global -GroupScope Global -GroupCategory Security -Path $groupsOU
            }
        }

        if (-not (Get-ADGroup -Filter "Name -eq '$($pair.DomainLocal)'" -ErrorAction SilentlyContinue)) {
            if ($PSCmdlet.ShouldProcess($pair.DomainLocal, 'Lokale Domänengruppe erstellen')) {
                New-ADGroup -Name $pair.DomainLocal -GroupScope DomainLocal -GroupCategory Security -Path $groupsOU
            }
        }

        if ($PSCmdlet.ShouldProcess($pair.DomainLocal, "Globale Gruppe '$($pair.Global)' verschachteln (AGDLP)")) {
            Add-ADGroupMember -Identity $pair.DomainLocal -Members $pair.Global -ErrorAction SilentlyContinue
        }
    }

    # 3. Test-Benutzer aus CSV importieren
    if (Test-Path -Path $CsvPath) {
        $users = Import-Csv -Path $CsvPath -Delimiter ';'
        $defaultPwd = Read-Host -Prompt 'Initialpasswort für neue Labor-Benutzer eingeben' -AsSecureString
        $usersOU = "OU=Users,$rootOU"

        foreach ($u in $users) {
            if (Get-ADUser -Filter "SamAccountName -eq '$($u.SamAccountName)'" -ErrorAction SilentlyContinue) {
                Write-Host "[INFO] Benutzer '$($u.SamAccountName)' existiert bereits." -ForegroundColor Yellow
                continue
            }

            if ($PSCmdlet.ShouldProcess($u.SamAccountName, "AD-Benutzer '$($u.GivenName) $($u.Surname)' anlegen")) {
                $userParams = @{
                    Name                  = "$($u.GivenName) $($u.Surname)"
                    GivenName             = $u.GivenName
                    Surname               = $u.Surname
                    SamAccountName        = $u.SamAccountName
                    UserPrincipalName     = "$($u.SamAccountName)@$dnsRoot"
                    Department            = $u.Department
                    Path                  = $usersOU
                    AccountPassword       = $defaultPwd
                    Enabled               = $true
                    ChangePasswordAtLogon = $false
                }
                New-ADUser @userParams

                if ($u.GroupName) {
                    Add-ADGroupMember -Identity $u.GroupName -Members $u.SamAccountName
                }
                Write-Host "[OK] Benutzer '$($u.SamAccountName)' angelegt und Gruppe '$($u.GroupName)' zugewiesen." -ForegroundColor Green
            }
        }
    }

    # 4. Beispiel-GPO erstellen & verknüpfen
    $gpoName = 'C_Sec_Disable_ControlPanel'
    if (-not (Get-GPO -Name $gpoName -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($gpoName, 'Basis-GPO erstellen und mit OU=Workstations verknüpfen')) {
            $gpo = New-GPO -Name $gpoName -Comment 'Beispiel-Richtlinie: Sperrt die klassische Systemsteuerung auf Clients'
            $regParams = @{
                Name      = $gpo.DisplayName
                Key       = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'
                ValueName = 'NoControlPanel'
                Type      = 'DWord'
                Value     = 1
            }
            Set-GPRegistryValue @regParams | Out-Null
            New-GPLink -Name $gpo.DisplayName -Target "OU=Workstations,$rootOU" -LinkEnabled Yes | Out-Null
            Write-Host "[OK] GPO '$gpoName' erstellt und mit OU=Workstations verknüpft." -ForegroundColor Green
        }
    }
}
catch {
    Write-Error "Fehler bei AD-Struktur-Initialisierung: $($_.Exception.Message)"
    exit 1
}
