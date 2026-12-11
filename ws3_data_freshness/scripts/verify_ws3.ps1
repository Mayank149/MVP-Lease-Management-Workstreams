<#
.SYNOPSIS
    Runs the WS3 verification & test suite (90_test_and_verify_ws3.sql).
.EXAMPLE
    .\ws3_data_freshness\scripts\verify_ws3.ps1 -DryRun
    .\ws3_data_freshness\scripts\verify_ws3.ps1 -Connection "workplace_dev"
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

$Ws3Root    = Resolve-Path (Join-Path $PSScriptRoot "..")
$ConfigPath = Join-Path $Ws3Root "config\ws3_config.psd1"
$SqlRoot    = Join-Path $Ws3Root "sql"

$Config = Import-PowerShellDataFile -Path $ConfigPath
if ([string]::IsNullOrWhiteSpace($Connection)) {
    $Connection = $Config.DefaultConnection
}

$VerifyFile = Join-Path $SqlRoot $Config.VerifySqlFile
if (-not (Test-Path $VerifyFile)) {
    throw "Missing verification SQL file: $VerifyFile"
}

Write-Host "=== WS3 Verification Runner ===" -ForegroundColor Cyan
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
        Write-Host "[BLOCKED] Neither 'snow' nor 'snowsql' found in PATH. Run ws3_data_freshness/sql/90_test_and_verify_ws3.sql in Snowsight." -ForegroundColor Red
        exit 1
    }
}

if ($SelectedTool -eq "snow") {
    & snow sql -c $Connection -f $VerifyFile
}
else {
    & snowsql -c $Connection -f $VerifyFile -o exit_on_error=true
}

exit $LASTEXITCODE
