<#
.SYNOPSIS
    Modular PowerShell deployment runner for WS4 (Agents and Search).
.DESCRIPTION
    Validates and executes WS4 SQL modules in deterministic order using Snowflake CLI
    (`snow`) or SnowSQL (`snowsql`). Supports -DryRun for offline validation, step
    ranges, and -Phase presets (baseline without WS2 vs full after WS2 semantic views).
.EXAMPLE
    .\ws4_agents_search\scripts\deploy_ws4.ps1 -DryRun
    .\ws4_agents_search\scripts\deploy_ws4.ps1 -Connection "workplace_dev" -FromStep 1 -ToStep 7
    .\ws4_agents_search\scripts\deploy_ws4.ps1 -Connection "workplace_dev" -FromStep 5 -ToStep 6
#>
[CmdletBinding()]
param(
    [string]$Connection = "",
    [ValidateSet("auto", "snow", "snowsql")]
    [string]$Tool = "auto",
    [ValidateSet("all", "baseline", "ws2_upgrade")]
    [string]$Phase = "all",
    [int]$FromStep = 0,
    [int]$ToStep = 7,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Ws4Root    = Resolve-Path (Join-Path $PSScriptRoot "..")
$ConfigPath = Join-Path $Ws4Root "config\ws4_config.psd1"
$SqlRoot    = Join-Path $Ws4Root "sql"

if (-not (Test-Path $ConfigPath)) {
    throw "Missing configuration file: $ConfigPath"
}

$Config = Import-PowerShellDataFile -Path $ConfigPath
if ([string]::IsNullOrWhiteSpace($Connection)) {
    $Connection = $Config.DefaultConnection
}

if ($Phase -eq "ws2_upgrade" -and $FromStep -eq 0 -and $ToStep -eq 7) {
    $FromStep = 5
    $ToStep   = 6
}

$FilesToRun = New-Object System.Collections.Generic.List[string]
foreach ($relPath in $Config.CoreSqlFiles) {
    if ($relPath -match '^(\d+)') {
        $stepNum = [int]$Matches[1]
        if ($Phase -eq "baseline" -and $stepNum -eq 5) {
            continue
        }
        if ($stepNum -ge $FromStep -and $stepNum -le $ToStep) {
            $FilesToRun.Add($relPath)
        }
    }
}

Write-Host "=== WS4 Agents and Search Deployer ===" -ForegroundColor Cyan
Write-Host "WS4 Root   : $Ws4Root"
Write-Host "Connection : $Connection"
Write-Host "Phase      : $Phase (Steps $FromStep .. $ToStep, DryRun=$DryRun)"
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
    Write-Host "[DRY RUN] All WS4 SQL modules verified locally. No Snowflake commands executed." -ForegroundColor Yellow
    Write-Host "Note: Step 00 requires ACCOUNTADMIN once; Steps 01..07 run as ROLE_WS4_AGENTS." -ForegroundColor Yellow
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
        Write-Host ""
        Write-Host "[BLOCKED] Neither Snowflake CLI ('snow') nor 'snowsql' was found in PATH." -ForegroundColor Red
        Write-Host "What to do:" -ForegroundColor Yellow
        Write-Host "  Option 1 (Fastest): Run ws4_agents_search/sql/00..07 in order in Snowsight Worksheets."
        Write-Host "  Option 2 (CLI):     Install Snowflake CLI (winget install Snowflake.SnowflakeCLI) and run 'snow connection add'."
        Write-Host "  See ws4_agents_search/docs/SNOWFLAKE_ISSUES_AND_FIXES.md for full instructions."
        exit 1
    }
}

foreach ($relPath in $FilesToRun) {
    $fullPath = Join-Path $SqlRoot $relPath
    Write-Host "--> Executing $relPath ..." -ForegroundColor Cyan
    if ($SelectedTool -eq "snow") {
        & snow sql -c $Connection -f $fullPath
    }
    else {
        & snowsql -c $Connection -f $fullPath -o exit_on_error=true
    }
    if ($LASTEXITCODE -ne 0) {
        throw "Execution failed for $relPath (exit code $LASTEXITCODE). Check ws4_agents_search/docs/SNOWFLAKE_ISSUES_AND_FIXES.md."
    }
    Write-Host "[OK] $relPath completed." -ForegroundColor Green
}

Write-Host ""
Write-Host "WS4 deployment completed successfully. Next: run verify_ws4.ps1." -ForegroundColor Green
