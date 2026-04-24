# winsys

> A one-stop-shop interactive Windows system administration tool.

`winsys` is a single-file PowerShell script that wraps the most common Windows
sysadmin tasks behind a clean, color-coded menu. It **self-elevates via UAC**
on launch, so you can double-click it from anywhere — no need to remember
"Run as Administrator."

```
            _
  __      _(_)_ __  ___ _   _ ___
  \ \ /\ / / | '_ \/ __| | | / __|
   \ V  V /| | | | \__ \ |_| \__ \
    \_/\_/ |_|_| |_|___/\__, |___/
                        |___/
```

This is the Windows companion to [linsys](https://github.com/the4rchangel/linsys).

---

## Features

- **Self-elevating** — if not launched as Administrator, it relaunches itself
  with a UAC prompt. Just double-click and click "Yes."
- **Single file, no dependencies** — pure PowerShell. Works on Windows
  PowerShell 5.1 (built into Windows 10/11) and PowerShell 7+.
- **Auto-detects winget vs Chocolatey** for package management.
- **Confirmation prompts** on every destructive action.
- **Color UI** with a consistent menu/submenu pattern.

### 12 menus, ~80+ actions

| # | Menu | Highlights |
|---|------|------------|
| 1 | Users & Groups | list/add/delete/rename/enable/disable users, set passwords, group membership, who's logged on |
| 2 | System Info & Resources | overview, CPU, memory, top processes, kill PID, env, time/timezone |
| 3 | Services | running/stopped, status, start/stop/restart, set startup type |
| 4 | Packages (winget/choco) | list, search, install, upgrade, uninstall, info |
| 5 | Networking | IP config, routes, DNS, listening ports, established connections, ping, traceroute, DNS lookup, public IP, flush DNS, reset Winsock |
| 6 | Disk & Storage | volumes, physical disks, partitions, largest dirs/files, SMART/reliability counters |
| 7 | Event Logs | System/Application/Security logs, errors-since-N-hours, failed logons (4625), clear log |
| 8 | Security & Firewall | Defender status / signatures / quick + full scan, firewall profiles, allow/block port rules, BitLocker status |
| 9 | Scheduled Tasks | list, info, run, enable/disable, delete |
| 10 | Windows Update | check, install all (via PSWindowsUpdate, auto-installed on first use), history, reboot pending check |
| 11 | Maintenance | SFC, DISM RestoreHealth, CHKDSK, Disk Cleanup, clean temp, empty Recycle Bin, flush DNS+ARP, gpupdate /force |
| 12 | Power | restart, shutdown, schedule, cancel scheduled, sign out, lock workstation |

---

## Install

### One-liner (recommended)

Open PowerShell and run:

```powershell
irm https://raw.githubusercontent.com/the4rchangel/winsys/master/install.ps1 | iex
```

This downloads `winsys.ps1` + `winsys.bat` to `%LOCALAPPDATA%\winsys` and adds
that folder to your user PATH. Open a new terminal and run:

```
winsys
```

### Manual install

1. Download or clone the repo.
2. Double-click **`winsys.bat`**, or right-click `winsys.ps1` -> Run with PowerShell.
3. Approve the UAC prompt.

That's it — no `Set-ExecutionPolicy`, no "Run as Administrator" right-click
required. The `.bat` launcher passes `-ExecutionPolicy Bypass` for the session,
and the script handles its own elevation.

---

## How self-elevation works

When `winsys.ps1` starts, it checks whether the current process is in the
Administrators role:

```powershell
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$p  = New-Object Security.Principal.WindowsPrincipal($id)
$p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
```

If not, it relaunches itself with `Start-Process -Verb RunAs`, which triggers
a UAC prompt, and the original (non-elevated) process exits. The new elevated
process picks up where the original would have started.

Result: **the user clicks one icon, clicks "Yes" once, and lands in an
admin-mode menu.** No special instructions, no copy-pasting, no fighting with
execution policy.

---

## Requirements

- Windows 10 / 11 / Server 2016+
- Windows PowerShell **5.1** (preinstalled) or PowerShell 7+
- Administrator rights on the machine (UAC will be prompted)

Optional, used only if installed:

| Tool | Used by |
|------|---------|
| `winget` | Packages menu (Windows 10 1809+ / Windows 11 — preinstalled) |
| `choco`  | Packages menu (fallback if winget missing) |
| `PSWindowsUpdate` module | Windows Update menu (offered for auto-install on first use) |
| BitLocker module | BitLocker status (preinstalled on Pro/Enterprise) |

---

## Usage

Launch via `winsys`, `winsys.bat`, or `powershell -File winsys.ps1`. Navigate
with the number keys; `b` (or `0`/`q`) goes back.

### Examples of what it does

- **Add a local user with admin rights**
  Users & Groups -> 2 -> follow prompts -> answer "y" to "Add to Administrators".
- **Open port 8000 inbound on the firewall**
  Security & Firewall -> 8 -> port `8000`, protocol `TCP`.
- **Find what's eating disk on C:**
  Disk & Storage -> 4 -> path `C:\`.
- **Show recent failed logon attempts**
  Event Logs -> 5 -> hours `48`.
- **One-shot Windows update**
  Windows Update -> 1 (check) -> 2 (install all). Module auto-installs on first run.

---

## Safety

- All commands run in-process via PowerShell cmdlets (no `Invoke-Expression`
  on user input).
- Destructive actions (`Remove-LocalUser`, `winget uninstall`, `Stop-Computer`,
  firewall disable, log clear, temp wipe, etc.) require explicit `y`
  confirmation.
- This tool runs **real administrative commands** on a real system. Read the
  prompts.

---

## Contributing

PRs welcome. The script is intentionally one file with a small `Menu` /
`MenuItem` framework at the top — adding a new feature is usually one
function plus one `$Menu.Add(...)` line.

```powershell
function Action-MyThing {
    Write-Color 'Doing the thing' Green
    Get-Something | Format-Table -AutoSize
}

$SystemMenu.Add('8', 'Do my thing', { Action-MyThing })
```

Helpers available: `Read-Value`, `Read-SecureValue`, `Read-Confirm`,
`Write-Color`, `Write-Title`, `Write-Step`, `Test-CommandExists`, `Pause-Menu`.

---

## License

MIT
