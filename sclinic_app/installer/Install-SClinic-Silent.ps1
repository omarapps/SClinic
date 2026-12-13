<#
.SYNOPSIS
  Silent & Portable Installer for S-Clinic ERP (Windows).
.DESCRIPTION
  - Installs S-Clinic ERP to D:\S-Clinic (or fallback if D: is missing) as a 100% portable app.
  - Database (sclinic.db), Backups, and Attachments stay inside <InstallDir>\sclinic_data\
    so formatting C: or reinstalling Windows NEVER loses data.
  - Preserves existing sclinic_data\ on upgrades and creates a pre-upgrade DB copy.
  - Unblocks binaries, creates Desktop & Start Menu shortcuts.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = $(if (Test-Path "D:\") { "D:\S-Clinic" } else { "$env:LOCALAPPDATA\S-Clinic" }),
    [string]$SourceDir = (Join-Path (Split-Path -Parent $PSScriptRoot) "build\windows\x64\runner\Release"),
    [switch]$Silent,
    [switch]$Launch
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path (Join-Path $SourceDir "sclinic_app.exe"))) {
    Write-Error "Release build not found at '$SourceDir'. Run 'flutter build windows --release' first."
    exit 1
}

if (-not $Silent) {
    Write-Host "=== S-Clinic ERP Portable Installer ===" -ForegroundColor Cyan
    Write-Host "Target Directory: $InstallDir"
}

# 1. Stop running instance safely to protect SQLite WAL files
$running = Get-Process -Name "sclinic_app" -ErrorAction SilentlyContinue
if ($running) {
    if (-not $Silent) { Write-Host "Stopping running S-Clinic instance..." -ForegroundColor Yellow }
    $running | Stop-Process -Force
    Start-Sleep -Milliseconds 800
}

# 2. Ensure target directories exist
New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
$dataDir = Join-Path $InstallDir "sclinic_data"
New-Item -ItemType Directory -Path $dataDir -Force | Out-Null

# 3. Pre-upgrade backup if database already exists
$dbPath = Join-Path $dataDir "sclinic.db"
if (Test-Path $dbPath) {
    $backupDir = Join-Path $dataDir "PreUpgradeBackups"
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    $stamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
    Copy-Item -Path $dbPath -Destination (Join-Path $backupDir "sclinic_before_upgrade_$stamp.db") -Force
    if (-not $Silent) { Write-Host "Pre-upgrade database backup created." -ForegroundColor Green }
}

# 4. Copy binaries & data/assets ONLY (never touch sclinic_data!)
Get-ChildItem -Path $SourceDir | Where-Object { $_.Name -ne "sclinic_data" } | ForEach-Object {
    $dest = Join-Path $InstallDir $_.Name
    if ($_.PSIsContainer) {
        Copy-Item -Path $_.FullName -Destination $dest -Recurse -Force
    } else {
        Copy-Item -Path $_.FullName -Destination $dest -Force
    }
}

# 5. Unblock executable and DLLs
Get-ChildItem -Path $InstallDir -Include *.exe, *.dll -Recurse | Unblock-File -ErrorAction SilentlyContinue

# 6. Create Desktop & Start Menu shortcuts
$exePath = Join-Path $InstallDir "sclinic_app.exe"
$wsh = New-Object -ComObject WScript.Shell

$desktopLink = Join-Path ([Environment]::GetFolderPath("Desktop")) "S-Clinic ERP.lnk"
$sc = $wsh.CreateShortcut($desktopLink)
$sc.TargetPath = $exePath
$sc.WorkingDirectory = $InstallDir
$sc.Description = "S-Clinic ERP - Dental Clinic & Booking System"
$sc.Save()

$startMenuDir = Join-Path ([Environment]::GetFolderPath("Programs")) "S-Clinic ERP"
New-Item -ItemType Directory -Path $startMenuDir -Force | Out-Null
$startLink = Join-Path $startMenuDir "S-Clinic ERP.lnk"
$sc2 = $wsh.CreateShortcut($startLink)
$sc2.TargetPath = $exePath
$sc2.WorkingDirectory = $InstallDir
$sc2.Save()

if (-not $Silent) {
    Write-Host "Installation completed cleanly at: $InstallDir" -ForegroundColor Green
    Write-Host "Database path: $dataDir\sclinic.db" -ForegroundColor Cyan
}

if ($Launch) {
    Start-Process -FilePath $exePath -WorkingDirectory $InstallDir
}
