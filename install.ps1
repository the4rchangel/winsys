<#
.SYNOPSIS
    Install winsys to %LOCALAPPDATA%\winsys and add it to your PATH so you can
    launch it from anywhere by typing `winsys`.

.EXAMPLE
    irm https://raw.githubusercontent.com/the4rchangel/winsys/master/install.ps1 | iex
#>

$ErrorActionPreference = 'Stop'

$installDir = Join-Path $env:LOCALAPPDATA 'winsys'
New-Item -ItemType Directory -Force -Path $installDir | Out-Null

$base = 'https://raw.githubusercontent.com/the4rchangel/winsys/master'
foreach ($file in 'winsys.ps1', 'winsys.bat') {
    Write-Host "Downloading $file..." -ForegroundColor Cyan
    Invoke-WebRequest -Uri "$base/$file" -OutFile (Join-Path $installDir $file) -UseBasicParsing
}

# Add to user PATH if not already present
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($userPath -notlike "*$installDir*") {
    [Environment]::SetEnvironmentVariable('Path', "$userPath;$installDir", 'User')
    Write-Host "Added $installDir to user PATH." -ForegroundColor Green
}

Write-Host ''
Write-Host "winsys installed to $installDir" -ForegroundColor Green
Write-Host "Open a NEW terminal and run: " -NoNewline
Write-Host 'winsys' -ForegroundColor Yellow
