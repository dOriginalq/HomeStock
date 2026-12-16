<#
.SYNOPSIS
    Kill-switch script to completely remove the temporary isolated Flutter SDK
    and all associated caches created for building and testing HomeStock.

.DESCRIPTION
    Run from PowerShell:
        .\cleanup_flutter_sdk.ps1
    Or one-liner from anywhere:
        Remove-Item -Recurse -Force "$env:USERPROFILE\.homestock-flutter-sdk"
#>

$SdkRoot = Join-Path $env:USERPROFILE ".homestock-flutter-sdk"

Write-Host "HomeStock Flutter SDK Kill Switch" -ForegroundColor Cyan
Write-Host "Target directory: $SdkRoot" -ForegroundColor Yellow

if (Test-Path $SdkRoot) {
    Write-Host "Removing isolated Flutter SDK, Dart SDK, Pub cache, and Gradle cache..." -ForegroundColor Yellow
    Remove-Item -LiteralPath $SdkRoot -Recurse -Force -ErrorAction SilentlyContinue

    # Handle any read-only git pack files if still present
    if (Test-Path $SdkRoot) {
        cmd /c "rmdir /s /q `"$SdkRoot`""
    }

    if (-not (Test-Path $SdkRoot)) {
        Write-Host "SUCCESS: Entire isolated Flutter SDK and caches have been completely deleted." -ForegroundColor Green
    } else {
        Write-Host "WARNING: Some files could not be removed (possibly locked by another process). Close any terminals/IDEs and re-run." -ForegroundColor Red
        exit 1
    }
} else {
    Write-Host "Nothing to delete: $SdkRoot does not exist." -ForegroundColor Green
}
