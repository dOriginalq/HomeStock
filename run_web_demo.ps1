<#
.SYNOPSIS
    Runs the compiled standalone HomeStock Web app without needing the Flutter SDK.

.DESCRIPTION
    Serves build/web on http://localhost:8080 using Python or Node.js.
    Works completely offline even after running .\cleanup_flutter_sdk.ps1.
#>

$WebDir = Join-Path $PSScriptRoot "build\web"
if (-not (Test-Path (Join-Path $WebDir "index.html"))) {
    Write-Host "ERROR: build\web\index.html not found. Build the web bundle first." -ForegroundColor Red
    exit 1
}

Write-Host "Starting standalone HomeStock Web App at http://localhost:8080 ..." -ForegroundColor Green
Write-Host "Press Ctrl+C to stop." -ForegroundColor Yellow

Start-Process "http://localhost:8080"

if (Get-Command python -ErrorAction SilentlyContinue) {
    python -m http.server 8080 --directory $WebDir
} elseif (Get-Command npx -ErrorAction SilentlyContinue) {
    npx --yes serve -s $WebDir -l 8080
} else {
    Write-Host "Neither Python nor Node.js (npx) was found. Serve '$WebDir' with any static file server." -ForegroundColor Red
    exit 1
}
