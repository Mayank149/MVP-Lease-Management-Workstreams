<#
.SYNOPSIS
    Runs the WS5 verification & completion test suite (90_test_and_verify_ws5.sql).
.EXAMPLE
    .\ws5_governance_evaluation\scripts\verify_ws5.ps1 -DryRun
    .\ws5_governance_evaluation\scripts\verify_ws5.ps1 -Connection "workplace_dev"
#>
[CmdletBinding()]
param(
    [string]$Connection = "",
    [ValidateSet("auto", "snow", "snowsql")]
    [string]$Tool = "auto",
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Ws5Root    = Resolve-Path (Join-Path $PSScriptRoot "..")
$ConfigPath = Join-Path $Ws5Root "config\ws5_config.psd1"
$SqlRoot    = Join-Path $Ws5Root "sql"

$Config = Import-PowerShellDataFile -Path $ConfigPath
if ([string]::IsNullOrWhiteSpace($Connection)) {
    $Connection = $Config.DefaultConnection
}

$VerifyFile = Join-Path $SqlRoot $Config.VerifySqlFile
if (-not (Test-Path $VerifyFile)) {
    throw "Missing verification SQL file: $VerifyFile"
}

Write-Host "=== WS5 Verification Runner ===" -ForegroundColor Cyan
Write-Host "Verification SQL: $VerifyFile"

if ($DryRun) {
    $lineCount = (Get-Content -Path $VerifyFile | Measure-Object -Line).Lines
    Write-Host "[DRY RUN] Verification script verified ($lineCount lines) and ready for Snowsight or CLI." -ForegroundColor Yellow
    exit 0
}

$SelectedTool = $Tool
if ($SelectedTool -eq "auto") {
    if (Get-Command "snow" -ErrorAction SilentlyContinue) {
        $SelectedTool = "snow"
    }
    elseif (Get-Command "snowsql" -ErrorAction SilentlyContinue) {
        $SelectedTool = "snowsql"
    }
    else {
        Write-Host "[BLOCKED] Neither 'snow' nor 'snowsql' found in PATH. Run ws5_governance_evaluation/sql/90_test_and_verify_ws5.sql in Snowsight." -ForegroundColor Red
        exit 1
    }
}

if ($SelectedTool -eq "snow") {
    & snow sql -c $Connection -f $VerifyFile
}
else {
    & snowsql -c $Connection -f $VerifyFile -o exit_on_error=true
}

if ($LASTEXITCODE -ne 0) {
    throw "WS5 verification failed (exit code $LASTEXITCODE)."
}

Write-Host "[SUCCESS] WS5 verification completed." -ForegroundColor Green
