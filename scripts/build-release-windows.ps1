param(
    [string]$LicensePublicKeyV1 = $env:SCLINIC_LICENSE_PUBKEY_V1,
    [string]$ShortCodeSecret = $env:SCLINIC_SHORT_CODE_SECRET
)

$ErrorActionPreference = 'Stop'
$AppDir = Join-Path $PSScriptRoot '..\sclinic_app'
Push-Location $AppDir

try {
    $argsList = @(
        'build', 'windows', '--release',
        '--obfuscate',
        '--split-debug-info=build/debug-symbols'
    )
    if (-not [string]::IsNullOrWhiteSpace($LicensePublicKeyV1)) {
        $argsList += "--dart-define=SCLINIC_LICENSE_PUBKEY_V1=$LicensePublicKeyV1"
    }
    if (-not [string]::IsNullOrWhiteSpace($ShortCodeSecret)) {
        $argsList += "--dart-define=SCLINIC_SHORT_CODE_SECRET=$ShortCodeSecret"
    }

    Write-Host "[SClinic] Building hardened Windows Release..." -ForegroundColor Cyan
    & flutter @argsList
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build windows --release failed with exit code $LASTEXITCODE"
    }

    $releaseDir = Join-Path $AppDir 'build\windows\x64\runner\Release'
    $sqlDll = Get-ChildItem -Path $releaseDir -Filter '*sql*.dll' -ErrorAction SilentlyContinue
    if (-not $sqlDll) {
        throw "Expected SQLCipher native asset DLL in $releaseDir, but none was found."
    }

    Write-Host "[SClinic] Release bundle verified at: $releaseDir" -ForegroundColor Green
    Write-Host "[SClinic] Native SQLite/SQLCipher DLLs:" -ForegroundColor Green
    $sqlDll | ForEach-Object { Write-Host "  - $($_.Name) ($($_.Length) bytes)" }
}
finally {
    Pop-Location
}
