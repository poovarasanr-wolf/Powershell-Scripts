# SMARTS Lab Admin Scripts

A collection of Windows PowerShell scripts used to administer and automate a ~70-PC university computer lab (rooms `AB3-311-01` … `AB3-311-71`, branded as the **SMARTS Lab**). The toolkit is run from a single main admin PC (`AB3-311-66`, `172.16.9.77`) and uses Windows Remote Management (WinRM), PowerShell remoting, PsExec, SMB, Robocopy, WMI/CIM, the registry, and scheduled tasks to perform fleet-wide operations in bulk.

Typical uses include enabling/disabling student and exam accounts, configuring automatic login, pushing files and software, managing wallpapers/lock screens, auditing firewall and compiler (gcc/flex/bison) status, joining machines to or removing them from a domain, triggering shutdowns/restarts, and fixing issues in the SMARTS Lab Portal app.

---

## Table of Contents

- [Purpose](#purpose)
- [Features](#features)
- [Tech Stack](#tech-stack)
- [Folder Structure](#folder-structure)
- [Lab Environment & Conventions](#lab-environment--conventions)
- [Setup Instructions](#setup-instructions)
- [Usage](#usage)
- [Security Notice](#security-notice)
- [Troubleshooting](#troubleshooting)
- [License](#license)

---

## Purpose

Managing 70 physical lab machines by hand is slow and error-prone. This repository centralizes the repeatable administration tasks a lab instructor/admin needs, so that a single command can, for example:

- Enable or disable the local `student` / `Exam` accounts on every PC.
- Deploy files, software (K7 antivirus, Wireshark, compilers) and environment settings.
- Standardize the desktop experience (wallpaper, lock screen, PATH variables).
- Power on/off or reboot the entire lab with a single script.
- Verify lab health (WinRM listeners, firewall profiles, domain membership, account state, compiler availability).

All scripts target machines either by hostname (`AB3-311-XX`) or by IP (`172.16.9.X`) and skip offline machines and the admin PC itself.

---

## Features

### Remote access & connectivity
- **WinRM enablement** on all clients (`Enable-PSRemoting`, firewall rule creation over port 5985, TrustedHosts configuration) — with manual guides for HTTP/HTTPS.
- **WinRM service status** checkers and reports.
- **PsExec-based bootstrap** for newly imaged/re-imaged machines.

### Account & login management
- Enable / disable / verify the local `student` account across all PCs.
- Create the `student` account with a standard password and add it to the `Users` group.
- Enable / disable **automatic login** for the `student` account via the `Winlogon` registry keys.
- Check, elevate, or demote `student` account privileges (admin vs. standard user).
- Create / enable / disable the `Exam` account, change its password, and manage interactive logon rights.

### Domain management (`Domain/`)
- Force all PCs into `WORKGROUP`.
- Join all PCs back to the `VITCC.AC` domain and reboot.
- Verify domain membership and WinRM availability across all machines.

### Deployment & configuration
- **Universal Copy Script** — copy a file/folder from the admin PC to remote machines over WinRM and verify arrival.
- **Deployment & Monitoring Script** — shared-SMB + Robocopy bulk deployment with a live progress dashboard and batch queue.
- **Universal Deletion Script** — remove files/folders across all PCs.
- **Environment PATH** scripts — add compiler toolchain paths (MinGW GCC, flex, bison/lex-yacc) to system/user PATH and verify `gcc`, `flex`, `bison` from the student command environment.
- **Wallpaper & lock screen** — apply machine-wide images (PersonalizationCSP + user registry hives) and restore previous settings.

### Monitoring & auditing
- Firewall profile audit (Domain/Private/Public) with WinRM-risk warnings.
- WinRM service status reports and "fast checker".
- K7 antivirus install, service verification, and tray update.
- Wireshark version verification (4.6.9).
- Compiler availability test with a parallel runspace pool and summary table.

### Lab control & UX
- Shutdown / restart all lab PCs (with a confirmation prompt), abort a pending shutdown, and force logoff.
- Screen lock, forced browser close, and opening a browser with a URL on remote desktops.
- **Application Launcher** — run an arbitrary executable on the interactive desktop of every PC via a temporary scheduled task.
- UI popup / custom shutdown message scripts.
- Cleanup of temp files and full student-profile cleanup (account, registry profile, `C:\Users\student*` folders).
- Fix for the SMARTS Lab Portal "old build warning" by rewriting `nativefier.json` as UTF-8 without BOM.

### Documentation
- `Lab-AB3-311-PowerShell-Admin-Guide.pdf` — admin guide.
- `Lab_AB3-311_PowerShell_Scripts_Bundle.txt` — 10 ready-to-save script blocks for one-time setup, student account management, domain moves, and cleanup.
- `Enable-WinRM-Manual.txt` — manual WinRM setup (quick config, winrm.cmd, HTTPS, verification, troubleshooting).
- `steup for Poweshell.txt` — quick steps to trust lab hosts and enable/disable the student account in bulk.

---

## Tech Stack

| Area | Technology |
| --- | --- |
| Scripting | Windows PowerShell 5.x (`.ps1`) |
| Remote management | WinRM / WS-Management, `Invoke-Command`, `New-PSSession`, `Copy-Item -ToSession` |
| Bootstrap tooling | PsExec (`psexec.exe`) for new/re-imaged PCs |
| File transfer | SMB shares (`New-SmbShare`), `robocopy`, `net use` |
| System introspection | WMI/CIM (`Win32_ComputerSystem`, `Win32_UserProfile`, `Win32_UserAccount`) |
| Configuration | Windows Registry (`HKLM`, `HKCU`, `HKEY_USERS`, `Winlogon`, `PersonalizationCSP`) |
| Scheduling | Temporary scheduled tasks for interactive-session actions (`Register-ScheduledTask`) |
| Security / permissions | `icacls`, `takeown`, firewall rules (`New-NetFirewallRule`) |
| Concurrency | PowerShell background jobs (`-AsJob`) and `runspacefactory` runspace pools |
| Text/data | JSON (`ConvertFrom-Json`/`ConvertTo-Json`), UTF-8 encoding handling |
| Platform | Windows 10/11 lab clients; admin PC `AB3-311-77` |

No third-party programming language or package manager is required — only built-in Windows tooling plus PsExec for a few bootstrap scripts.

---

## Folder Structure

```
Powershell Scripts/
├── README.md                                  # This documentation
├── .gitignore                                 # Ignored files/secrets
├── Enable-WinRM-Manual.txt                    # Manual WinRM setup guide
├── Lab_AB3-311_PowerShell_Scripts_Bundle.txt  # 10 ready-to-save script blocks
├── Lab-AB3-311-PowerShell-Admin-Guide.pdf     # Admin guide (PDF)
├── SMARTS LAB Portal Error FIX.ps1            # Portal nativefier.json fix
├── steup for Poweshell.txt                    # Quick bulk student enable/disable steps
├── Verify-Student.ps1                         # Student account state check
├── WinRM Service Status fast cheker.ps1       # Quick WinRM status check
│
├── Domain/                                    # Domain / workgroup membership scripts
│   ├── Force-All-To-Workgroup.ps1
│   ├── Joined VITCC.AC & Rebooting.ps1
│   ├── Turn On WinRM on Clients.ps1
│   └── Verify Domian  All 70 PCs.ps1
│
└── Powershell Scripts/                        # Main operational toolkit
    ├── ABORTED-SHUTDOWN.ps1
    ├── Application Launcher.ps1
    ├── clearing Temp files.ps1
    ├── Deployment & Monitoring Script.ps1
    ├── Force Close_Browser.ps1
    ├── Forced Logoff.ps1
    ├── K7 Update.ps1
    ├── Lab Mode Switcher.ps1
    ├── Open_Browser_With_Link.ps1
    ├── Restart-Lab-All.ps1
    ├── Screen Lock.ps1
    ├── Shutdown & Custom Popup MSG.ps1
    ├── Shutdown-Lab-All.ps1
    ├── Student Cleanup Script.ps1
    ├── UI Popup Script.ps1
    ├── Universal Copy Script.ps1
    ├── Universal Deletion Script.ps1
    ├── WinRM Service Status Report Script.ps1
    │
    ├── Exam login/                            # Exam account management
    │   ├── Exam User Disable.ps1
    │   ├── Exam User Enable.ps1
    │   ├── Exam User Interactive Enable and Disable.ps1
    │   ├── Password Change - Exam User.ps1
    │   └── Users Checking.ps1
    │
    ├── installation/                          # Software install/verify
    │   ├── K7 install.ps1
    │   ├── K7 Service Verification Script.ps1
    │   └── verify if Wireshark version 4.6.9.ps1
    │
    ├── Setting/                               # Machine configuration & audits
    │   ├── Clean-All-Except-Admin-Public.ps1
    │   ├── Exam User Create.ps1
    │   ├── Firewall Status Audit Script.ps1
    │   ├── Restor-Set-Wallpaper-LockScreen-All.ps1
    │   ├── Set-Wallpaper-LockScreen-All.ps1
    │   ├── SETTINGS LOCKED SAFELY.ps1
    │   ├── User Checker.ps1
    │   ├── Verify-Users-Folders.ps1
    │   │
    │   └── Environment PATH/                  # Compiler toolchain PATH setup/tests
    │       ├── Add PATH Variables.ps1
    │       ├── GCC PATH ADD System Varibales.ps1
    │       └── Test gcc and yacc and lex.ps1
    │
    └── Student login/                         # Student account & auto-login control
        ├── Checking 'student' account privileges.ps1
        ├── Demoting 'student' accounts to Standard User.ps1
        ├── Disable-AutoLogin-All.ps1
        ├── Disable-Student.ps1
        ├── Elevate-Students-To-Admin.ps1
        ├── Enable-AutoLogin-student-All.ps1
        ├── Enable-Student.ps1
        └── Student User Interactive Enable and Disable.ps1
```

---

## Lab Environment & Conventions

- **Admin PC:** `AB3-311-66` at `172.16.9.77` — run all scripts here from an elevated PowerShell.
- **Clients:** `AB3-311-02` … `AB3-311-71` at `172.16.9.2` … `172.16.9.71` (with a mapping quirk where PC `01` uses `172.16.9.71`).
- **Local admin account:** `Admin` / `admin` (password defined inside each script).
- **Student account:** `student` (default password `student123`).
- **Exam account:** `Exam`.
- Many scripts build the target list with `1..70 | ForEach-Object { "AB3-311-{0:D2}" -f $_ }` and skip `$env:COMPUTERNAME` (the admin PC).
- Offline machines are detected with `Test-Connection` and skipped; results are color-coded (green success, yellow warning, red error, gray offline).

---

## Setup Instructions

### 1. Prerequisites
- Windows admin PC with **PowerShell 5.x** or later, run as **Administrator**.
- The lab machines reachable on the network (Private/Domain network profile — Public blocks WinRM).
- `PsExec.exe` available in `C:\Windows\System32` for the scripts that bootstrap new/re-imaged PCs.

### 2. Configure the admin PC (one time)
From an elevated PowerShell, run (or use the `0-AdminPC-OneTime-Setup.ps1` block from the bundle file):

```powershell
Set-Service -Name WinRM -StartupType Automatic
Start-Service -Name WinRM
Set-ExecutionPolicy -Scope LocalMachine -ExecutionPolicy RemoteSigned -Force
winrm set winrm/config/client '@{TrustedHosts="AB3-311-*,172.16.9.*"}'
ipconfig /flushdns
```

The bundle script also appends hostname→IP entries to `C:\Windows\System32\drivers\etc\hosts`.

### 3. Enable WinRM on the clients (one time / after re-imaging)
Run the `0B-Enable-WinRM-Clients.ps1` block from the bundle, or `Domain/Turn On WinRM on Clients.ps1`, or follow `Enable-WinRM-Manual.txt`:

```powershell
Enable-PSRemoting -SkipNetworkProfileCheck -Force
# Create an inbound firewall rule for TCP 5985 (WinRM-HTTP)
```

Verify with:

```powershell
Test-WSMan -ComputerName AB3-311-02
Get-Service WinRM
```

### 4. Get the scripts
Clone this repository onto the admin PC:

```powershell
git clone https://github.com/poovarasanr-wolf/smarts-lab-admin-scripts.git
cd smarts-lab-admin-scripts
```

### 5. Adjust credentials and targets
Before running anything, **edit the configuration variables at the top of each script** (`$pass`, `$LabIPs`, `$targetPCs`, `$sourcePath`, `$adminIP`, etc.) to match your environment. Consider replacing hardcoded passwords with `Get-Credential` (see [Security Notice](#security-notice)).

---

## Usage

All scripts are executed from an elevated PowerShell on the admin PC:

```powershell
powershell -ExecutionPolicy Bypass -File .\<Script-Name>.ps1
```

Common workflows:

| Goal | Script |
| --- | --- |
| Check the student account state everywhere | `.\Verify-Student.ps1` |
| Enable / disable student logins before/after lab hours | `.\Powershell Scripts\Student login\Enable-Student.ps1` / `Disable-Student.ps1` |
| Set up automatic student login | `.\Powershell Scripts\Student login\Enable-AutoLogin-student-All.ps1` |
| Enable / disable Exam accounts for a test | `.\Powershell Scripts\Exam login\Exam User Enable.ps1` / `Exam User Disable.ps1` |
| Deploy a folder to all PCs | `.\Powershell Scripts\Deployment & Monitoring Script.ps1` |
| Copy a single file/folder | `.\Powershell Scripts\Universal Copy Script.ps1` |
| Apply wallpaper & lock screen | `.\Powershell Scripts\Setting\Set-Wallpaper-LockScreen-All.ps1` |
| Audit firewall profiles | `.\Powershell Scripts\Setting\Firewall Status Audit Script.ps1` |
| Verify gcc / flex / bison for students | `.\Powershell Scripts\Setting\Environment PATH\Test gcc and yacc and lex.ps1` |
| Update K7 antivirus | `.\Powershell Scripts\K7 Update.ps1` |
| Move machines to WORKGROUP / rejoin domain | `.\Domain\Force-All-To-Workgroup.ps1` / `Joined VITCC.AC & Rebooting.ps1` |
| Shut down / restart the whole lab | `.\Powershell Scripts\Shutdown-Lab-All.ps1` / `Restart-Lab-All.ps1` |
| Fix SMARTS Lab Portal warning | `.\SMARTS LAB Portal Error FIX.ps1` |

> **Tip:** Start with a verification/audit script (e.g. `Verify-Student.ps1`) to confirm WinRM connectivity before running a change script.

---

## Security Notice

> ⚠️ **These scripts were written for an isolated, trusted lab network and contain hardcoded plaintext credentials** (local admin and student passwords, and in the bundle a domain service-account password). They are published to a **public** repository for reference/educational use.
>
> Before using them in any real environment:
> - Replace plaintext passwords with `Get-Credential`, a secrets manager, or environment variables.
> - Restrict WinRM with HTTPS (port 5986) and certificates rather than TrustedHosts `*`.
> - Never commit real credentials to git. Rotate any password that has been exposed in this repository.
> - Run destructive scripts (shutdown, cleanup, deletion, domain changes) only after testing on a single machine.

---

## Troubleshooting

- **"WinRM error" / auth failures:** confirm the client is online, the network profile is Private/Domain, the WinRM service is running, the firewall rule for TCP 5985 exists, and TrustedHosts includes the target; see `Enable-WinRM-Manual.txt`.
- **Public firewall profile ON:** WinRM is blocked — switch the profile to Private or adjust the firewall rule (`Firewall Status Audit Script.ps1` flags this).
- **"NO USER LOGGED IN":** interactive-launch scripts need an active console session; log in on the target first.
- **Offline machines:** expected behavior — scripts skip them; verify power/network and re-run.
- **Execution policy errors:** run with `-ExecutionPolicy Bypass` or set `RemoteSigned` (see setup step 2).

---

## License

Provided as-is for internal lab administration and reference. Use at your own risk; no warranty is expressed or implied.
