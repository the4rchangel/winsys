<#
.SYNOPSIS
    winsys - one-stop interactive Windows system administration tool.

.DESCRIPTION
    Single-file PowerShell script with a menu-driven UI covering users, system
    info, services, packages (winget/choco), networking, disk/storage, event
    logs, security, scheduled tasks, Windows Update, maintenance, and power.

    Self-elevating: if not launched as Administrator, it relaunches itself
    with a UAC prompt. Works on Windows PowerShell 5.1 and PowerShell 7+.

.LINK
    https://github.com/the4rchangel/winsys
#>

# ------------------------------------------------------------------
# Self-elevation
# ------------------------------------------------------------------
function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p  = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-IsAdmin)) {
    $hostExe = (Get-Process -Id $PID).Path
    if (-not $hostExe) { $hostExe = 'powershell.exe' }

    $scriptPath = $PSCommandPath
    if (-not $scriptPath) { $scriptPath = $MyInvocation.MyCommand.Path }

    $argList = @(
        '-NoProfile',
        '-ExecutionPolicy', 'Bypass',
        '-File', "`"$scriptPath`""
    )
    if ($args) { $argList += $args }

    try {
        Start-Process -FilePath $hostExe -Verb RunAs -ArgumentList $argList | Out-Null
    } catch {
        Write-Host "Elevation cancelled or failed: $($_.Exception.Message)" -ForegroundColor Red
        Read-Host 'Press Enter to exit'
    }
    exit
}

$ErrorActionPreference = 'Continue'
$Script:Version        = '1.0.0'

# ------------------------------------------------------------------
# UI helpers
# ------------------------------------------------------------------
function Write-Color { param([string]$Text, [ConsoleColor]$Color = 'Gray') Write-Host $Text -ForegroundColor $Color }
function Write-Title { param([string]$Text)
    $bar = ('-' * 62)
    Write-Host ''
    Write-Color "  $Text" Magenta
    Write-Color "  $bar" DarkGray
}
function Write-Step { param([string]$Text) Write-Color "> $Text" DarkGray }

function Pause-Menu { param([string]$Msg = 'Press Enter to continue...')
    Write-Host ''
    Read-Host $Msg | Out-Null
}

function Read-Value {
    param([string]$Prompt, [string]$Default = $null, [switch]$AllowEmpty)
    $suffix = if ($Default) { " [$Default]" } else { '' }
    while ($true) {
        $val = Read-Host "? $Prompt$suffix"
        if ([string]::IsNullOrWhiteSpace($val)) {
            if ($null -ne $Default -and $Default -ne '') { return $Default }
            if ($AllowEmpty) { return '' }
            Write-Color '  value required' Red
            continue
        }
        return $val.Trim()
    }
}

function Read-Confirm {
    param([string]$Prompt, [bool]$Default = $false)
    $d = if ($Default) { 'Y/n' } else { 'y/N' }
    $ans = (Read-Host "! $Prompt [$d]").Trim().ToLower()
    if ([string]::IsNullOrEmpty($ans)) { return $Default }
    return @('y','yes','true','1') -contains $ans
}

function Read-SecureValue {
    param([string]$Prompt = 'Password')
    return Read-Host "? $Prompt" -AsSecureString
}

function Invoke-Action {
    param([scriptblock]$Body, [string]$Description)
    if ($Description) { Write-Step $Description }
    try { & $Body } catch { Write-Color "Error: $($_.Exception.Message)" Red }
}

function Test-CommandExists { param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

# ------------------------------------------------------------------
# Menu framework
# ------------------------------------------------------------------
class MenuItem {
    [string]$Key
    [string]$Label
    [scriptblock]$Action
    MenuItem([string]$k,[string]$l,[scriptblock]$a){ $this.Key=$k; $this.Label=$l; $this.Action=$a }
}

class Menu {
    [string]$Title
    [System.Collections.Generic.List[MenuItem]]$Items
    [bool]$IsRoot
    Menu([string]$t,[bool]$root){ $this.Title=$t; $this.IsRoot=$root; $this.Items=[System.Collections.Generic.List[MenuItem]]::new() }
    [void] Add([string]$k,[string]$l,[scriptblock]$a){ $this.Items.Add([MenuItem]::new($k,$l,$a)) }

    [void] Show() {
        while ($true) {
            Clear-Host
            $bar = ('-' * 62)
            Write-Color "+$bar+" Blue
            Write-Color ("| " + $this.Title.PadRight(60) + "|") Blue
            Write-Color "+$bar+" Blue
            foreach ($it in $this.Items) {
                Write-Host ("  {0,2}) {1}" -f $it.Key, $it.Label)
            }
            $exit = if ($this.IsRoot) { 'Exit' } else { 'Back' }
            Write-Host ("   b) $exit")
            Write-Host ''
            $choice = (Read-Host '? Select').Trim().ToLower()
            if ($choice -in @('b','q','exit','quit','0')) { return }
            $match = $this.Items | Where-Object { $_.Key -eq $choice } | Select-Object -First 1
            if (-not $match) { Write-Color 'Invalid selection.' Red; Pause-Menu; continue }
            try {
                Clear-Host
                Write-Title ">> $($match.Label)"
                & $match.Action
            } catch {
                Write-Color "Error: $($_.Exception.Message)" Red
            }
            Pause-Menu
        }
    }
}

# ==================================================================
# USERS & GROUPS
# ==================================================================
function Action-UsersList {
    Get-LocalUser | Sort-Object Name |
        Format-Table Name, Enabled, LastLogon, PasswordRequired, Description -AutoSize
}

function Action-UserAdd {
    $name = Read-Value 'Username'
    $full = Read-Value 'Full name' -Default '' -AllowEmpty
    $desc = Read-Value 'Description' -Default '' -AllowEmpty
    $pw   = Read-SecureValue 'Password'
    $never = Read-Confirm 'Password never expires?' $false
    $params = @{ Name = $name; Password = $pw }
    if ($full) { $params.FullName = $full }
    if ($desc) { $params.Description = $desc }
    if ($never) { $params.PasswordNeverExpires = $true }
    New-LocalUser @params | Format-List Name, FullName, Enabled, Description
    if (Read-Confirm 'Add to Administrators group?' $false) {
        Add-LocalGroupMember -Group 'Administrators' -Member $name
    }
}

function Action-UserDelete {
    $name = Read-Value 'Username to delete'
    if (Read-Confirm "Really delete user '$name'?" $false) {
        Remove-LocalUser -Name $name
        Write-Color "Deleted $name" Green
    }
}

function Action-UserPassword {
    $name = Read-Value 'Username'
    $pw = Read-SecureValue 'New password'
    Set-LocalUser -Name $name -Password $pw
    if (Read-Confirm 'Force change at next logon?' $false) {
        net user $name /logonpasswordchg:yes | Out-Null
    }
    Write-Color 'Password updated.' Green
}

function Action-UserEnable  { Enable-LocalUser  -Name (Read-Value 'Username to enable') }
function Action-UserDisable { Disable-LocalUser -Name (Read-Value 'Username to disable') }

function Action-UserRename {
    $old = Read-Value 'Current username'
    $new = Read-Value 'New username'
    Rename-LocalUser -Name $old -NewName $new
}

function Action-LoggedOn {
    if (Test-CommandExists 'quser') { quser }
    else { query user 2>$null }
}

function Action-GroupsList {
    Get-LocalGroup | Sort-Object Name | Format-Table Name, Description -AutoSize
}

function Action-GroupAdd {
    $g = Read-Value 'New group name'
    $d = Read-Value 'Description' -Default '' -AllowEmpty
    New-LocalGroup -Name $g -Description $d | Format-List Name, Description
}

function Action-GroupRemove {
    $g = Read-Value 'Group name'
    if (Read-Confirm "Delete group '$g'?" $false) { Remove-LocalGroup -Name $g }
}

function Action-GroupMembers {
    $g = Read-Value 'Group name' -Default 'Administrators'
    Get-LocalGroupMember -Group $g | Format-Table Name, ObjectClass, PrincipalSource -AutoSize
}

function Action-GroupAddMember {
    $g = Read-Value 'Group' -Default 'Administrators'
    $u = Read-Value 'Username (or DOMAIN\user)'
    Add-LocalGroupMember -Group $g -Member $u
}

function Action-GroupRemoveMember {
    $g = Read-Value 'Group'
    $u = Read-Value 'Username'
    Remove-LocalGroupMember -Group $g -Member $u
}

$UsersMenu = [Menu]::new('Users & Groups', $false)
$UsersMenu.Add('1', 'List local users',          { Action-UsersList })
$UsersMenu.Add('2', 'Add user',                  { Action-UserAdd })
$UsersMenu.Add('3', 'Delete user',               { Action-UserDelete })
$UsersMenu.Add('4', 'Set/reset password',        { Action-UserPassword })
$UsersMenu.Add('5', 'Enable account',            { Action-UserEnable })
$UsersMenu.Add('6', 'Disable account',           { Action-UserDisable })
$UsersMenu.Add('7', 'Rename account',            { Action-UserRename })
$UsersMenu.Add('8', 'Who is logged on',          { Action-LoggedOn })
$UsersMenu.Add('9', 'List local groups',         { Action-GroupsList })
$UsersMenu.Add('10','Create group',              { Action-GroupAdd })
$UsersMenu.Add('11','Delete group',              { Action-GroupRemove })
$UsersMenu.Add('12','Show group members',        { Action-GroupMembers })
$UsersMenu.Add('13','Add user to group',         { Action-GroupAddMember })
$UsersMenu.Add('14','Remove user from group',    { Action-GroupRemoveMember })

# ==================================================================
# SYSTEM INFO
# ==================================================================
function Action-SysOverview {
    $os  = Get-CimInstance Win32_OperatingSystem
    $cs  = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $bios= Get-CimInstance Win32_BIOS
    $up   = (Get-Date) - $os.LastBootUpTime
    [pscustomobject]@{
        Hostname      = $env:COMPUTERNAME
        User          = "$env:USERDOMAIN\$env:USERNAME"
        OS            = "$($os.Caption) $($os.Version)"
        Build         = $os.BuildNumber
        Architecture  = $os.OSArchitecture
        Manufacturer  = $cs.Manufacturer
        Model         = $cs.Model
        Serial        = $bios.SerialNumber
        CPU           = $cpu.Name
        Cores         = "$($cpu.NumberOfCores) phys / $($cpu.NumberOfLogicalProcessors) logical"
        RAM_GB        = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
        Uptime        = ('{0}d {1}h {2}m' -f $up.Days, $up.Hours, $up.Minutes)
        LastBoot      = $os.LastBootUpTime
    } | Format-List
}

function Action-CpuInfo {
    Get-CimInstance Win32_Processor |
        Format-List Name, Manufacturer, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed, L2CacheSize, L3CacheSize
}

function Action-MemoryInfo {
    $os = Get-CimInstance Win32_OperatingSystem
    $totalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
    $freeGB  = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
    [pscustomobject]@{
        TotalGB = $totalGB; FreeGB = $freeGB; UsedGB = [math]::Round($totalGB - $freeGB, 2)
        UsedPct = [math]::Round((($totalGB - $freeGB) / $totalGB) * 100, 1)
    } | Format-List
    Get-CimInstance Win32_PhysicalMemory |
        Format-Table BankLabel, DeviceLocator, @{n='SizeGB';e={[math]::Round($_.Capacity/1GB,1)}}, Speed, Manufacturer -AutoSize
}

function Action-TopProcesses {
    Get-Process | Sort-Object CPU -Descending |
        Select-Object -First 20 Id, ProcessName,
            @{n='CPU(s)';e={[math]::Round($_.CPU,1)}},
            @{n='RAM(MB)';e={[math]::Round($_.WorkingSet64/1MB,1)}},
            StartTime |
        Format-Table -AutoSize
}

function Action-KillProcess {
    $pidOrName = Read-Value 'PID or process name'
    if ($pidOrName -match '^\d+$') { Stop-Process -Id ([int]$pidOrName) -Force -PassThru }
    else { Stop-Process -Name $pidOrName -Force -PassThru }
}

function Action-EnvVars {
    Get-ChildItem Env: | Sort-Object Name | Format-Table Name, Value -AutoSize
}

function Action-DateTime {
    Get-Date | Format-List
    Get-TimeZone | Format-List
    if (Read-Confirm 'Sync time now (w32tm /resync)?' $false) {
        w32tm /resync
    }
}

$SystemMenu = [Menu]::new('System Info & Resources', $false)
$SystemMenu.Add('1','System overview',     { Action-SysOverview })
$SystemMenu.Add('2','CPU info',            { Action-CpuInfo })
$SystemMenu.Add('3','Memory info',         { Action-MemoryInfo })
$SystemMenu.Add('4','Top 20 processes',    { Action-TopProcesses })
$SystemMenu.Add('5','Kill process',        { Action-KillProcess })
$SystemMenu.Add('6','Environment vars',    { Action-EnvVars })
$SystemMenu.Add('7','Date/Time/Timezone',  { Action-DateTime })

# ==================================================================
# SERVICES
# ==================================================================
function Action-SvcRunning {
    Get-Service | Where-Object Status -eq 'Running' |
        Sort-Object DisplayName |
        Format-Table Name, DisplayName, StartType -AutoSize
}

function Action-SvcStopped {
    Get-Service | Where-Object Status -eq 'Stopped' |
        Sort-Object DisplayName |
        Format-Table Name, DisplayName, StartType -AutoSize
}

function Action-SvcStatus {
    $n = Read-Value 'Service name'
    Get-Service -Name $n | Format-List Name, DisplayName, Status, StartType, DependentServices, ServicesDependedOn
}

function Action-SvcStart   { Start-Service   -Name (Read-Value 'Service name') -PassThru }
function Action-SvcStop    { Stop-Service    -Name (Read-Value 'Service name') -Force -PassThru }
function Action-SvcRestart { Restart-Service -Name (Read-Value 'Service name') -Force -PassThru }

function Action-SvcSetStart {
    $n = Read-Value 'Service name'
    $t = Read-Value 'Startup type (Automatic|AutomaticDelayedStart|Manual|Disabled)' -Default 'Automatic'
    Set-Service -Name $n -StartupType $t
}

$ServicesMenu = [Menu]::new('Services', $false)
$ServicesMenu.Add('1','List running services',     { Action-SvcRunning })
$ServicesMenu.Add('2','List stopped services',     { Action-SvcStopped })
$ServicesMenu.Add('3','Service status',            { Action-SvcStatus })
$ServicesMenu.Add('4','Start service',             { Action-SvcStart })
$ServicesMenu.Add('5','Stop service',              { Action-SvcStop })
$ServicesMenu.Add('6','Restart service',           { Action-SvcRestart })
$ServicesMenu.Add('7','Set startup type',          { Action-SvcSetStart })

# ==================================================================
# PACKAGES (winget / choco)
# ==================================================================
function Get-PackageManager {
    if (Test-CommandExists 'winget') { return 'winget' }
    if (Test-CommandExists 'choco')  { return 'choco' }
    return $null
}

function Action-PkgList {
    $pm = Get-PackageManager
    if (-not $pm) { Write-Color 'No package manager (winget/choco) found.' Red; return }
    if ($pm -eq 'winget') { winget list } else { choco list --local-only }
}

function Action-PkgSearch {
    $pm = Get-PackageManager; if (-not $pm) { Write-Color 'No PM found.' Red; return }
    $q = Read-Value 'Search query'
    if ($pm -eq 'winget') { winget search $q } else { choco search $q }
}

function Action-PkgInstall {
    $pm = Get-PackageManager; if (-not $pm) { Write-Color 'No PM found.' Red; return }
    $name = Read-Value 'Package id/name'
    if ($pm -eq 'winget') {
        winget install --id $name --accept-package-agreements --accept-source-agreements
    } else { choco install $name -y }
}

function Action-PkgUpgrade {
    $pm = Get-PackageManager; if (-not $pm) { Write-Color 'No PM found.' Red; return }
    $name = Read-Value 'Package id/name (blank = upgrade all)' -Default '' -AllowEmpty
    if ($pm -eq 'winget') {
        if ($name) { winget upgrade --id $name --accept-package-agreements --accept-source-agreements }
        else      { winget upgrade --all --accept-package-agreements --accept-source-agreements }
    } else {
        if ($name) { choco upgrade $name -y } else { choco upgrade all -y }
    }
}

function Action-PkgRemove {
    $pm = Get-PackageManager; if (-not $pm) { Write-Color 'No PM found.' Red; return }
    $name = Read-Value 'Package id/name'
    if (-not (Read-Confirm "Uninstall '$name'?" $false)) { return }
    if ($pm -eq 'winget') { winget uninstall --id $name } else { choco uninstall $name -y }
}

function Action-PkgInfo {
    $pm = Get-PackageManager; if (-not $pm) { Write-Color 'No PM found.' Red; return }
    $name = Read-Value 'Package id/name'
    if ($pm -eq 'winget') { winget show --id $name } else { choco info $name }
}

$PackagesMenu = [Menu]::new('Packages (winget / choco)', $false)
$PackagesMenu.Add('1','List installed',     { Action-PkgList })
$PackagesMenu.Add('2','Search',             { Action-PkgSearch })
$PackagesMenu.Add('3','Install',            { Action-PkgInstall })
$PackagesMenu.Add('4','Upgrade',            { Action-PkgUpgrade })
$PackagesMenu.Add('5','Uninstall',          { Action-PkgRemove })
$PackagesMenu.Add('6','Show package info',  { Action-PkgInfo })

# ==================================================================
# NETWORKING
# ==================================================================
function Action-NetInterfaces {
    Get-NetIPConfiguration | Format-List InterfaceAlias, InterfaceDescription, IPv4Address, IPv6Address, IPv4DefaultGateway, DNSServer
}

function Action-NetIpConfig { ipconfig /all }

function Action-NetRoutes {
    Get-NetRoute -AddressFamily IPv4 |
        Sort-Object RouteMetric |
        Format-Table DestinationPrefix, NextHop, RouteMetric, ifIndex, InterfaceAlias -AutoSize
}

function Action-NetDns {
    Get-DnsClientServerAddress |
        Where-Object ServerAddresses |
        Format-Table InterfaceAlias, AddressFamily, ServerAddresses -AutoSize
}

function Action-NetListening {
    Get-NetTCPConnection -State Listen |
        Sort-Object LocalPort |
        Select-Object LocalAddress, LocalPort, OwningProcess,
            @{n='Process';e={(Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName}} |
        Format-Table -AutoSize
}

function Action-NetEstablished {
    Get-NetTCPConnection -State Established |
        Sort-Object RemoteAddress |
        Select-Object LocalAddress, LocalPort, RemoteAddress, RemotePort, OwningProcess,
            @{n='Process';e={(Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName}} |
        Format-Table -AutoSize
}

function Action-NetPing {
    $h = Read-Value 'Host' -Default '1.1.1.1'
    $c = Read-Value 'Count' -Default '4'
    Test-Connection -ComputerName $h -Count ([int]$c)
}

function Action-NetTrace {
    $h = Read-Value 'Host' -Default '1.1.1.1'
    Test-NetConnection -ComputerName $h -TraceRoute -InformationLevel Detailed
}

function Action-NetResolve {
    $h = Read-Value 'Host'
    Resolve-DnsName -Name $h
}

function Action-NetPubIp {
    try { (Invoke-RestMethod -Uri 'https://api.ipify.org?format=json' -TimeoutSec 5).ip }
    catch { Write-Color "Failed: $_" Red }
}

function Action-NetFlushDns {
    ipconfig /flushdns
    Write-Color 'DNS cache flushed.' Green
}

function Action-NetReset {
    if (Read-Confirm 'Reset Winsock and TCP/IP stack? (requires reboot)' $false) {
        netsh winsock reset
        netsh int ip reset
        Write-Color 'Done. Reboot to fully apply.' Yellow
    }
}

$NetworkingMenu = [Menu]::new('Networking', $false)
$NetworkingMenu.Add('1', 'IP configuration (summary)',   { Action-NetInterfaces })
$NetworkingMenu.Add('2', 'ipconfig /all',                { Action-NetIpConfig })
$NetworkingMenu.Add('3', 'Routing table',                { Action-NetRoutes })
$NetworkingMenu.Add('4', 'DNS servers',                  { Action-NetDns })
$NetworkingMenu.Add('5', 'Listening ports',              { Action-NetListening })
$NetworkingMenu.Add('6', 'Established connections',      { Action-NetEstablished })
$NetworkingMenu.Add('7', 'Ping host',                    { Action-NetPing })
$NetworkingMenu.Add('8', 'Traceroute',                   { Action-NetTrace })
$NetworkingMenu.Add('9', 'DNS lookup',                   { Action-NetResolve })
$NetworkingMenu.Add('10','Public IP',                    { Action-NetPubIp })
$NetworkingMenu.Add('11','Flush DNS cache',              { Action-NetFlushDns })
$NetworkingMenu.Add('12','Reset Winsock + TCP/IP',       { Action-NetReset })

# ==================================================================
# DISK & STORAGE
# ==================================================================
function Action-DiskVolumes {
    Get-Volume | Sort-Object DriveLetter |
        Format-Table DriveLetter, FileSystemLabel, FileSystem, HealthStatus,
            @{n='SizeGB';e={[math]::Round($_.Size/1GB,1)}},
            @{n='FreeGB';e={[math]::Round($_.SizeRemaining/1GB,1)}},
            @{n='UsedPct';e={if($_.Size){[math]::Round((($_.Size-$_.SizeRemaining)/$_.Size)*100,1)}else{0}}} -AutoSize
}

function Action-DiskPhysical {
    Get-PhysicalDisk |
        Format-Table DeviceId, FriendlyName, MediaType, BusType, HealthStatus, OperationalStatus,
            @{n='SizeGB';e={[math]::Round($_.Size/1GB,1)}} -AutoSize
}

function Action-DiskMap {
    Get-Disk | Format-Table Number, FriendlyName, PartitionStyle, OperationalStatus,
        @{n='SizeGB';e={[math]::Round($_.Size/1GB,1)}} -AutoSize
    Write-Host ''
    Get-Partition | Format-Table DiskNumber, PartitionNumber, DriveLetter, Type,
        @{n='SizeGB';e={[math]::Round($_.Size/1GB,1)}} -AutoSize
}

function Action-DiskLargestDirs {
    $path = Read-Value 'Path' -Default 'C:\'
    Write-Step "Scanning top-level dirs of $path (this may take a while)..."
    Get-ChildItem -Path $path -Directory -ErrorAction SilentlyContinue |
        ForEach-Object {
            $size = (Get-ChildItem -LiteralPath $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue |
                Measure-Object -Property Length -Sum).Sum
            [pscustomobject]@{ Path=$_.FullName; SizeGB=[math]::Round(($size/1GB),2) }
        } | Sort-Object SizeGB -Descending | Select-Object -First 20 | Format-Table -AutoSize
}

function Action-DiskLargestFiles {
    $path = Read-Value 'Path' -Default 'C:\Users'
    Write-Step "Scanning $path for largest files..."
    Get-ChildItem -Path $path -Recurse -File -Force -ErrorAction SilentlyContinue |
        Sort-Object Length -Descending | Select-Object -First 20 |
        Format-Table @{n='SizeMB';e={[math]::Round($_.Length/1MB,1)}}, FullName -AutoSize
}

function Action-DiskSmart {
    Get-PhysicalDisk | Get-StorageReliabilityCounter |
        Format-List DeviceId, Wear, Temperature, ReadErrorsTotal, WriteErrorsTotal, PowerOnHours
}

$StorageMenu = [Menu]::new('Disk & Storage', $false)
$StorageMenu.Add('1','Volumes (drives)',         { Action-DiskVolumes })
$StorageMenu.Add('2','Physical disks',           { Action-DiskPhysical })
$StorageMenu.Add('3','Disks + partitions',       { Action-DiskMap })
$StorageMenu.Add('4','Largest directories',      { Action-DiskLargestDirs })
$StorageMenu.Add('5','Largest files',            { Action-DiskLargestFiles })
$StorageMenu.Add('6','SMART / reliability',      { Action-DiskSmart })

# ==================================================================
# EVENT LOGS
# ==================================================================
function Action-LogSystem {
    Get-WinEvent -LogName System -MaxEvents 50 |
        Format-Table TimeCreated, LevelDisplayName, ProviderName, Id, Message -Wrap
}

function Action-LogApp {
    Get-WinEvent -LogName Application -MaxEvents 50 |
        Format-Table TimeCreated, LevelDisplayName, ProviderName, Id, Message -Wrap
}

function Action-LogSecurity {
    Get-WinEvent -LogName Security -MaxEvents 50 |
        Format-Table TimeCreated, Id, Message -Wrap
}

function Action-LogErrors {
    $hours = [int](Read-Value 'Look back how many hours' -Default '24')
    $since = (Get-Date).AddHours(-$hours)
    Get-WinEvent -FilterHashtable @{ LogName='System','Application'; Level=1,2; StartTime=$since } -ErrorAction SilentlyContinue |
        Sort-Object TimeCreated -Descending |
        Format-Table TimeCreated, LevelDisplayName, LogName, ProviderName, Id, Message -Wrap
}

function Action-LogFailedLogons {
    $hours = [int](Read-Value 'Look back how many hours' -Default '24')
    $since = (Get-Date).AddHours(-$hours)
    Get-WinEvent -FilterHashtable @{ LogName='Security'; Id=4625; StartTime=$since } -ErrorAction SilentlyContinue |
        Select-Object -First 50 TimeCreated,
            @{n='Account';e={ ($_.Properties[5].Value) }},
            @{n='SourceIP';e={ ($_.Properties[19].Value) }} |
        Format-Table -AutoSize
}

function Action-LogClear {
    $log = Read-Value 'Log name (System, Application, Security)'
    if (Read-Confirm "Clear log '$log'?" $false) {
        wevtutil cl $log
        Write-Color "Cleared $log." Green
    }
}

$LogsMenu = [Menu]::new('Event Logs', $false)
$LogsMenu.Add('1','System log (last 50)',         { Action-LogSystem })
$LogsMenu.Add('2','Application log (last 50)',    { Action-LogApp })
$LogsMenu.Add('3','Security log (last 50)',       { Action-LogSecurity })
$LogsMenu.Add('4','Errors + warnings since N hrs',{ Action-LogErrors })
$LogsMenu.Add('5','Failed logons (4625)',         { Action-LogFailedLogons })
$LogsMenu.Add('6','Clear a log',                  { Action-LogClear })

# ==================================================================
# SECURITY (Defender, Firewall, BitLocker)
# ==================================================================
function Action-DefenderStatus {
    Get-MpComputerStatus | Format-List AntivirusEnabled, RealTimeProtectionEnabled, BehaviorMonitorEnabled,
        AntispywareSignatureLastUpdated, AntivirusSignatureLastUpdated, QuickScanEndTime, FullScanEndTime
}

function Action-DefenderUpdate { Update-MpSignature; Write-Color 'Signatures updated.' Green }

function Action-DefenderQuickScan { Start-MpScan -ScanType QuickScan }

function Action-DefenderFullScan {
    if (Read-Confirm 'Full scan can take hours. Run now?' $false) { Start-MpScan -ScanType FullScan }
}

function Action-FirewallProfiles {
    Get-NetFirewallProfile | Format-Table Name, Enabled, DefaultInboundAction, DefaultOutboundAction -AutoSize
}

function Action-FirewallEnable {
    Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled True
    Write-Color 'Firewall enabled on all profiles.' Green
}

function Action-FirewallDisable {
    if (Read-Confirm 'Really disable firewall on all profiles?' $false) {
        Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled False
    }
}

function Action-FirewallAllowPort {
    $name = Read-Value 'Rule name' -Default ('winsys-allow-' + (Get-Random))
    $port = Read-Value 'Port (e.g. 3389 or 8000-8100)'
    $proto= Read-Value 'Protocol (TCP|UDP)' -Default 'TCP'
    $dir  = Read-Value 'Direction (Inbound|Outbound)' -Default 'Inbound'
    New-NetFirewallRule -DisplayName $name -Direction $dir -Action Allow -Protocol $proto -LocalPort $port |
        Format-List DisplayName, Direction, Action, Enabled
}

function Action-FirewallBlockPort {
    $name = Read-Value 'Rule name' -Default ('winsys-block-' + (Get-Random))
    $port = Read-Value 'Port'
    $proto= Read-Value 'Protocol (TCP|UDP)' -Default 'TCP'
    $dir  = Read-Value 'Direction (Inbound|Outbound)' -Default 'Inbound'
    New-NetFirewallRule -DisplayName $name -Direction $dir -Action Block -Protocol $proto -LocalPort $port |
        Format-List DisplayName, Direction, Action, Enabled
}

function Action-FirewallListRules {
    Get-NetFirewallRule | Where-Object Enabled -eq 'True' |
        Sort-Object Direction, DisplayName |
        Format-Table DisplayName, Direction, Action, Profile -AutoSize
}

function Action-BitLockerStatus {
    if (Test-CommandExists 'Get-BitLockerVolume') {
        Get-BitLockerVolume | Format-Table MountPoint, VolumeStatus, EncryptionPercentage, ProtectionStatus, KeyProtector -AutoSize
    } else { Write-Color 'BitLocker module not available.' Yellow }
}

$SecurityMenu = [Menu]::new('Security', $false)
$SecurityMenu.Add('1', 'Defender status',          { Action-DefenderStatus })
$SecurityMenu.Add('2', 'Update Defender signatures', { Action-DefenderUpdate })
$SecurityMenu.Add('3', 'Quick scan',                { Action-DefenderQuickScan })
$SecurityMenu.Add('4', 'Full scan',                 { Action-DefenderFullScan })
$SecurityMenu.Add('5', 'Firewall profile status',   { Action-FirewallProfiles })
$SecurityMenu.Add('6', 'Enable firewall',           { Action-FirewallEnable })
$SecurityMenu.Add('7', 'Disable firewall',          { Action-FirewallDisable })
$SecurityMenu.Add('8', 'Allow port (new rule)',     { Action-FirewallAllowPort })
$SecurityMenu.Add('9', 'Block port (new rule)',     { Action-FirewallBlockPort })
$SecurityMenu.Add('10','List enabled firewall rules', { Action-FirewallListRules })
$SecurityMenu.Add('11','BitLocker status',          { Action-BitLockerStatus })

# ==================================================================
# SCHEDULED TASKS
# ==================================================================
function Action-TasksList {
    Get-ScheduledTask | Where-Object State -ne 'Disabled' |
        Sort-Object TaskPath, TaskName |
        Format-Table TaskName, State, TaskPath -AutoSize
}

function Action-TaskInfo {
    $n = Read-Value 'Task name'
    Get-ScheduledTask -TaskName $n | Format-List *
    Get-ScheduledTaskInfo -TaskName $n | Format-List *
}

function Action-TaskRun     { Start-ScheduledTask  -TaskName (Read-Value 'Task name') }
function Action-TaskEnable  { Enable-ScheduledTask -TaskName (Read-Value 'Task name') }
function Action-TaskDisable { Disable-ScheduledTask -TaskName (Read-Value 'Task name') }
function Action-TaskDelete  {
    $n = Read-Value 'Task name'
    if (Read-Confirm "Delete task '$n'?" $false) { Unregister-ScheduledTask -TaskName $n -Confirm:$false }
}

$TasksMenu = [Menu]::new('Scheduled Tasks', $false)
$TasksMenu.Add('1','List enabled tasks',  { Action-TasksList })
$TasksMenu.Add('2','Show task info',      { Action-TaskInfo })
$TasksMenu.Add('3','Run task now',        { Action-TaskRun })
$TasksMenu.Add('4','Enable task',         { Action-TaskEnable })
$TasksMenu.Add('5','Disable task',        { Action-TaskDisable })
$TasksMenu.Add('6','Delete task',         { Action-TaskDelete })

# ==================================================================
# WINDOWS UPDATE
# ==================================================================
function Ensure-PSWindowsUpdate {
    if (Get-Module -ListAvailable -Name PSWindowsUpdate) { return $true }
    Write-Color 'PSWindowsUpdate module not installed.' Yellow
    if (Read-Confirm 'Install it now from PSGallery?' $true) {
        try {
            Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope AllUsers | Out-Null
            Install-Module -Name PSWindowsUpdate -Force -Scope AllUsers -AllowClobber
            Import-Module PSWindowsUpdate
            return $true
        } catch { Write-Color "Install failed: $_" Red; return $false }
    }
    return $false
}

function Action-UpdateCheck {
    if (-not (Ensure-PSWindowsUpdate)) { return }
    Get-WindowsUpdate
}

function Action-UpdateInstall {
    if (-not (Ensure-PSWindowsUpdate)) { return }
    if (Read-Confirm 'Install all available updates?' $true) {
        Install-WindowsUpdate -AcceptAll -IgnoreReboot
    }
}

function Action-UpdateHistory {
    if (Get-Module -ListAvailable -Name PSWindowsUpdate) {
        Get-WUHistory | Select-Object -First 30 Date, Title, Result | Format-Table -AutoSize
    } else {
        Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 30 |
            Format-Table HotFixID, Description, InstalledOn, InstalledBy -AutoSize
    }
}

function Action-UpdateRebootCheck {
    $needed = $false
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $needed = $true }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $needed = $true }
    if ($needed) { Write-Color 'A reboot is pending.' Yellow }
    else         { Write-Color 'No pending reboot detected.' Green }
}

$UpdateMenu = [Menu]::new('Windows Update', $false)
$UpdateMenu.Add('1','Check for updates',     { Action-UpdateCheck })
$UpdateMenu.Add('2','Install all updates',   { Action-UpdateInstall })
$UpdateMenu.Add('3','Update history',        { Action-UpdateHistory })
$UpdateMenu.Add('4','Reboot pending?',       { Action-UpdateRebootCheck })

# ==================================================================
# MAINTENANCE
# ==================================================================
function Action-MaintSfc  { sfc /scannow }
function Action-MaintDism { DISM /Online /Cleanup-Image /RestoreHealth }
function Action-MaintChkdsk {
    $d = Read-Value 'Drive letter' -Default 'C'
    chkdsk "${d}:" /scan
}
function Action-MaintCleanmgr { Start-Process cleanmgr.exe -ArgumentList '/sageset:1' -Wait; Start-Process cleanmgr.exe -ArgumentList '/sagerun:1' }
function Action-MaintTemp {
    if (-not (Read-Confirm 'Delete user + Windows temp files?' $false)) { return }
    foreach ($p in @($env:TEMP, "$env:WINDIR\Temp")) {
        Write-Step "Cleaning $p"
        Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Color 'Temp cleared.' Green
}
function Action-MaintRecycleBin {
    if (Read-Confirm 'Empty Recycle Bin (all drives)?' $false) {
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
        Write-Color 'Recycle Bin emptied.' Green
    }
}
function Action-MaintFlushAll {
    ipconfig /flushdns
    if (Test-CommandExists 'arp') { arp -d * }
    Write-Color 'DNS + ARP caches flushed.' Green
}
function Action-MaintGpupdate { gpupdate /force }

$MaintenanceMenu = [Menu]::new('Maintenance', $false)
$MaintenanceMenu.Add('1','SFC /scannow',                { Action-MaintSfc })
$MaintenanceMenu.Add('2','DISM RestoreHealth',          { Action-MaintDism })
$MaintenanceMenu.Add('3','CHKDSK (scan)',               { Action-MaintChkdsk })
$MaintenanceMenu.Add('4','Disk Cleanup (cleanmgr)',     { Action-MaintCleanmgr })
$MaintenanceMenu.Add('5','Clean temp folders',          { Action-MaintTemp })
$MaintenanceMenu.Add('6','Empty Recycle Bin',           { Action-MaintRecycleBin })
$MaintenanceMenu.Add('7','Flush DNS + ARP caches',      { Action-MaintFlushAll })
$MaintenanceMenu.Add('8','Force Group Policy update',   { Action-MaintGpupdate })

# ==================================================================
# POWER
# ==================================================================
function Action-PowerReboot {
    if (Read-Confirm 'Restart computer NOW?' $false) { Restart-Computer -Force }
}
function Action-PowerShutdown {
    if (Read-Confirm 'Shut down NOW?' $false) { Stop-Computer -Force }
}
function Action-PowerSchedule {
    $secs = Read-Value 'Delay in seconds' -Default '300'
    $msg  = Read-Value 'Message' -Default 'System will shut down for maintenance'
    if (Read-Confirm "Schedule shutdown in $secs seconds?" $false) {
        shutdown /s /t $secs /c $msg
    }
}
function Action-PowerCancel { shutdown /a }
function Action-PowerLogoff { if (Read-Confirm 'Sign out current user?' $false) { logoff } }
function Action-PowerLock   { rundll32.exe user32.dll,LockWorkStation }

$PowerMenu = [Menu]::new('Power', $false)
$PowerMenu.Add('1','Restart now',             { Action-PowerReboot })
$PowerMenu.Add('2','Shut down now',           { Action-PowerShutdown })
$PowerMenu.Add('3','Schedule shutdown',       { Action-PowerSchedule })
$PowerMenu.Add('4','Cancel scheduled shutdown',{ Action-PowerCancel })
$PowerMenu.Add('5','Sign out',                { Action-PowerLogoff })
$PowerMenu.Add('6','Lock workstation',        { Action-PowerLock })

# ==================================================================
# ROOT MENU
# ==================================================================
function Show-Banner {
    $art = @'
            _
  __      _(_)_ __  ___ _   _ ___
  \ \ /\ / / | '_ \/ __| | | / __|
   \ V  V /| | | | \__ \ |_| \__ \
    \_/\_/ |_|_| |_|___/\__, |___/
                        |___/
'@
    Write-Color $art Magenta
    Write-Host "  winsys v$Script:Version - one-stop Windows system administration"
    Write-Color '  https://github.com/the4rchangel/winsys' DarkGray
    Write-Color "  Running elevated as $env:USERDOMAIN\$env:USERNAME on $env:COMPUTERNAME" Green
    Write-Host ''
}

$Main = [Menu]::new('winsys - Main Menu', $true)
$Main.Add('1', 'Users & Groups',              { $UsersMenu.Show() })
$Main.Add('2', 'System Info & Resources',     { $SystemMenu.Show() })
$Main.Add('3', 'Services',                    { $ServicesMenu.Show() })
$Main.Add('4', 'Packages (winget/choco)',     { $PackagesMenu.Show() })
$Main.Add('5', 'Networking',                  { $NetworkingMenu.Show() })
$Main.Add('6', 'Disk & Storage',              { $StorageMenu.Show() })
$Main.Add('7', 'Event Logs',                  { $LogsMenu.Show() })
$Main.Add('8', 'Security & Firewall',         { $SecurityMenu.Show() })
$Main.Add('9', 'Scheduled Tasks',             { $TasksMenu.Show() })
$Main.Add('10','Windows Update',              { $UpdateMenu.Show() })
$Main.Add('11','Maintenance',                 { $MaintenanceMenu.Show() })
$Main.Add('12','Power',                       { $PowerMenu.Show() })

Clear-Host
Show-Banner
Pause-Menu 'Press Enter to enter the menu...'
try { $Main.Show() } catch { Write-Color "Fatal: $($_.Exception.Message)" Red }
Clear-Host
Write-Color 'Goodbye.' Green
Pause-Menu 'Press Enter to close window'
