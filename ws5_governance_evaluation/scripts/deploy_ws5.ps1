<#
.SYNOPSIS
    Modular PowerShell deployment runner for WS5 (Governance and Evaluation).
.DESCRIPTION
    Validates and executes WS5 SQL modules in deterministic order using Snowflake CLI
    (`snow`) or SnowSQL (`snowsql`). Supports -DryRun for offline validation and
    -FromStep / -ToStep ranges.
.EXAMPLE
    .\ws5_governance_evaluation\scripts\deploy_ws5.ps1 -DryRun
    .\ws5_governance_evaluation\scripts\deploy_ws5.ps1 -Connection "workplace_dev" -FromStep 0 -ToStep 6
#>
[CmdletBinding()]
param(
    [string]$Connection = "",
    [ValidateSet("auto", "snow", "snowsql")]
    [string]$Tool = "auto",
    [int]$FromStep = 0,
    [int]$ToStep = 6,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Ws5Root    = Resolve-Path (Join-Path $PSScriptRoot "..")
$ConfigPath = Join-Path $Ws5Root "config\ws5_config.psd1"
$SqlRoot    = Join-Path $Ws5Root "sql"

if (-not (Test-Path $ConfigPath)) {
    throw "Missing configuration file: $ConfigPath"
}

$Config = Import-PowerShellDataFile -Path $ConfigPath
if ([string]::IsNullOrWhiteSpace($Connection)) {
    $Connection = $Config.DefaultConnection
}

$FilesToRun = New-Object System.Collections.Generic.List[string]
foreach ($relPath in $Config.CoreSqlFiles) {
    if ($relPath -match '^(\d+)') {
        $stepNum = [int]$Matches[1]
        if ($stepNum -ge $FromStep -and $stepNum -le $ToStep) {
            $FilesToRun.Add($relPath)
        }
    }
}

Write-Host "=== WS5 Governance and Evaluation Deployer ===" -ForegroundColor Cyan
Write-Host "WS5 Root   : $Ws5Root"
Write-Host "Connection : $Connection"
Write-Host "Steps      : $FromStep .. $ToStep (DryRun=$DryRun)"
Write-Host ""

foreach ($relPath in $FilesToRun) {
    $fullPath = Join-Path $SqlRoot $relPath
    if (-not (Test-Path $fullPath)) {
        throw "Missing SQL module: $fullPath"
    }
    $lineCount = (Get-Content -Path $fullPath | Measure-Object -Line).Lines
    Write-Host ("  [READY] {0,-44} ({1} lines)" -f $relPath, $lineCount) -ForegroundColor Gray
}

if ($DryRun) {
    Write-Host ""
    Write-Host "[DRY RUN] All WS5 SQL modules verified locally. No Snowflake commands executed." -ForegroundColor Yellow
    Write-Host "Note: Steps 00..06 run as ROLE_WS5_GOVERNANCE (requires Enterprise Edition for RAP/Masking/Tags)." -ForegroundColor Yellow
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
        Write-Host "[BLOCKED] Neither 'snow' nor 'snowsql' found in PATH." -ForegroundColor Red
        Write-Host "Action: Run ws5_governance_evaluation/sql/*.sql in Snowsight in numerical order (00..06), or install Snowflake CLI (`winget install Snowflake.SnowflakeCLI`)." -ForegroundColor Yellow
        exit 1
    }
}

foreach ($relPath in $FilesToRun) {
    $fullPath = Join-Path $SqlRoot $relPath
    Write-Host "[EXEC] $relPath ..." -ForegroundColor Green
    if ($SelectedTool -eq "snow") {
        & snow sql -c $Connection -f $fullPath
    }
    else {
        & snowsql -c $Connection -f $fullPath -o exit_on_error=true
    }
    if ($LASTEXITCODE -ne 0) {
        throw "Execution failed on $relPath (exit code $LASTEXITCODE)."
    }
}

Write-Host ""
Write-Host "[SUCCESS] WS5 deployment completed." -ForegroundColor Green
