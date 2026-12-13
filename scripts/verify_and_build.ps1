$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot

function Invoke-CheckedCommand {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    Write-Host "`n>>> $Command $($Arguments -join ' ')" -ForegroundColor Cyan
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed with exit code ${LASTEXITCODE}: $Command $($Arguments -join ' ')"
    }
}

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Flutter SDK is not on PATH. Install Flutter and reopen PowerShell.'
}
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    throw 'Node.js/npm is not on PATH. Install Node.js and reopen PowerShell.'
}

Push-Location $projectRoot
try {
    Write-Host 'Campus Connect release verification' -ForegroundColor Green
    Invoke-CheckedCommand -Command 'flutter' -Arguments @('doctor', '-v')
    Invoke-CheckedCommand -Command 'flutter' -Arguments @('pub', 'get')
    Invoke-CheckedCommand -Command 'flutter' -Arguments @('analyze')
    Invoke-CheckedCommand -Command 'flutter' -Arguments @('test')

    Push-Location (Join-Path $projectRoot 'cloudflare\grade-worker')
    try {
        Invoke-CheckedCommand -Command 'npm' -Arguments @('ci')
        Invoke-CheckedCommand -Command 'npm' -Arguments @('test')
    }
    finally {
        Pop-Location
    }

    Invoke-CheckedCommand -Command 'flutter' -Arguments @('build', 'apk', '--release')

    $apk = Join-Path $projectRoot 'build\app\outputs\flutter-apk\app-release.apk'
    if (Test-Path $apk) {
        Write-Host "`nRelease APK created: $apk" -ForegroundColor Green
    }
    else {
        throw 'Flutter reported success but the expected release APK was not found.'
    }
}
finally {
    Pop-Location
}
