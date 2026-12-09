# ps-hyperv-ad-lab

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207%2B-5391FE?logo=powershell&logoColor=white)
![Hyper-V](https://img.shields.io/badge/Virtualization-Windows%2011%20Hyper--V-0078D6?logo=windows&logoColor=white)
![Active Directory](https://img.shields.io/badge/Infrastructure-AD%20DS%20%7C%20DNS%20%7C%20DHCP-10b981)
![License](https://img.shields.io/badge/License-MIT-22c55e)

Automatisierter Aufbau einer isolierten **Windows 11 Hyper-V Active-Directory-Testumgebung** per PowerShell – inklusive internem vSwitch, Windows NAT, Generation-2-VMs (Dynamic Memory, Differencing Disks, Secure Boot & vTPM), AD DS, DNS, DHCP, AGDLP-Gruppenstruktur und Basis-GPO.

---

## Netzwerk- & Labor-Architektur

```mermaid
flowchart TB
    INET["Internet / Host-Netz"] --> NAT["Windows NAT (NAT-HyperV-Lab)<br/>Host-Gateway: 192.168.10.1/24"]
    NAT --> VSW["Interner vSwitch (vSwitch-Lab-Internal)<br/>Subnetz: 192.168.10.0/24"]
    VSW --> DC["DC01 (Windows Server)<br/>192.168.10.10 | AD DS, DNS, DHCP"]
    VSW --> SRV["SRV01 (Member Server)<br/>192.168.10.20 | DNS -> .10"]
    VSW --> CL["CL01 (Windows 11 Client)<br/>DHCP (.100 - .200) | Secure Boot & vTPM"]
```

### IP- und Subnetzplan (`192.168.10.0/24`)

| Host / Rolle | IPv4-Adresse | Subnetzmaske | Gateway | Primärer DNS | Beschreibung |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Hyper-V Host (vEthernet)** | `192.168.10.1` | `255.255.255.0` | – | – | Internes Gateway + Windows NAT |
| **DC01** | `192.168.10.10` | `255.255.255.0` | `192.168.10.1` | `127.0.0.1` | Domain Controller (`corp.local`), DNS, DHCP |
| **SRV01** | `192.168.10.20` | `255.255.255.0` | `192.168.10.1` | `192.168.10.10` | Member Server (File-/App-Server) |
| **Clients (`CL01`, ...)** | `192.168.10.100–200` | `255.255.255.0` | `192.168.10.1` | `192.168.10.10` | Automatische Vergabe per DHCP |

---

## Projektstruktur

```text
ps-hyperv-ad-lab/
├── config/
│   ├── lab.example.json                 # Referenz-Netzwerk- und Domänenparameter
│   └── users.example.csv                # Beispiel-Benutzerliste für den AD-Import
├── scripts/
│   ├── 01-New-LabNetwork.ps1            # Interner vSwitch, Host-Gateway (.1) & Windows NAT
│   ├── 02-New-LabVMs.ps1                # Gen-2 VMs (Dynamic Memory, Differencing Disks, vTPM)
│   ├── 03-Install-DomainController.ps1  # AD DS, DNS, DHCP-Installation & Scope-Konfiguration
│   ├── 04-Join-MemberServer.ps1         # Statische IP (.20), DNS auf DC01 & Domain Join
│   └── 05-Initialize-ADStructure.ps1    # OUs, AGDLP-Gruppen, CSV-Benutzerimport & GPO
├── .gitignore
├── LICENSE
└── README.md
```

---

## Ablauf (Schritt für Schritt)

### Auf dem Hyper-V-Host (als Administrator)
```powershell
# 1. Isoliertes Labornetzwerk & Windows NAT anlegen (vorab per -WhatIf prüfbar)
.\scripts\01-New-LabNetwork.ps1 -WhatIf
.\scripts\01-New-LabNetwork.ps1

# 2. Generation-2-VMs (DC01, SRV01, CL01) erstellen
# Optional mit vorbereiteten Sysprep-Parent-VHDX als Differencing Disks:
.\scripts\02-New-LabVMs.ps1 -ServerParentVhdx 'C:\HyperV-Base\Base-Server2022.vhdx'
```

### In der VM `DC01` (nach Windows-Server-Installation)
```powershell
# 3a. Statische IP (.10), AD DS / DNS / DHCP installieren & Forest erstellen (startet neu)
.\scripts\03-Install-DomainController.ps1

# 3b. Nach dem Neustart: DHCP-Server in AD autorisieren & Scope (.100-.200) anlegen
.\scripts\03-Install-DomainController.ps1 -ConfigureDhcp

# 4. OU-Struktur, AGDLP-Gruppen, CSV-Testbenutzer & Beispiel-GPO anlegen
.\scripts\05-Initialize-ADStructure.ps1
```

### In der VM `SRV01`
```powershell
# 5. Statische IP (.20), DNS auf DC01 (.10) setzen und der Domäne beitreten
.\scripts\04-Join-MemberServer.ps1
```

---

## Wichtige Grundsätze im Aufbau

* **Netzwerk-Isolation:** Durch `-SwitchType Internal` + `New-NetNat` sind DHCP-Kollisionen mit dem Heimnetz ausgeschlossen.
* **Speicherschonung:** Unterstützung für **Differencing Disks** (Parent/Child-VHDX) und **Dynamic Memory** (1–4 GB RAM).
* **AGDLP-Berechtigungsmodell:** Benutzer → Globale Gruppen (`GG_*`) → Lokale Domänengruppen (`DL_*`), sauber getrennt unter `OU=Corp`.
* **Keine Klartext-Passwörter im Code:** DSRM- und Benutzerpasswörter werden zur Laufzeit sicher über `Read-Host -AsSecureString` abgefragt.
* **`-WhatIf`-Unterstützung:** Kritische Host- und AD-Skripte unterstützen `SupportsShouldProcess`.

---

## Autor

**Jan Behrend** – Angehender Fachinformatiker für Systemintegration (FISI)  
Fokus: Hyper-V-Virtualisierung, Windows Server, Active Directory, Netzwerktechnik & PowerShell-Automatisierung.
