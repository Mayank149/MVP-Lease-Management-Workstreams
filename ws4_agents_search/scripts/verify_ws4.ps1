<#
.SYNOPSIS
    Runs the WS4 verification & completion test suite (90_test_and_verify_ws4.sql).
.EXAMPLE
    .\ws4_agents_search\scripts\verify_ws4.ps1 -DryRun
    .\ws4_agents_search\scripts\verify_ws4.ps1 -Connection "workplace_dev"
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

$Ws4Root    = Resolve-Path (Join-Path $PSScriptRoot "..")
$ConfigPath = Join-Path $Ws4Root "config\ws4_config.psd1"
$SqlRoot    = Join-Path $Ws4Root "sql"

$Config = Import-PowerShellDataFile -Path $ConfigPath
if ([string]::IsNullOrWhiteSpace($Connection)) {
    $Connection = $Config.DefaultConnection
}

$VerifyFile = Join-Path $SqlRoot $Config.VerifySqlFile
if (-not (Test-Path $VerifyFile)) {
    throw "Missing verification SQL file: $VerifyFile"
}

Write-Host "=== WS4 Verification Runner ===" -ForegroundColor Cyan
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
        Write-Host "[BLOCKED] Neither 'snow' nor 'snowsql' found in PATH. Run ws4_agents_search/sql/90_test_and_verify_ws4.sql in Snowsight." -ForegroundColor Red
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
