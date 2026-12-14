<#
.SYNOPSIS
    Modular PowerShell deployment runner for WS2 (Semantics and Reference).
.DESCRIPTION
    Validates and executes WS2 SQL modules in deterministic order using Snowflake CLI
    (`snow`) or SnowSQL (`snowsql`). Supports -DryRun for offline validation, step
    ranges, and -Phase presets (M1 utilisation only vs M3 cross-domain full).
.EXAMPLE
    .\ws2_semantics_reference\scripts\deploy_ws2.ps1 -DryRun
    .\ws2_semantics_reference\scripts\deploy_ws2.ps1 -Connection "workplace_dev" -Phase m1_utilisation
    .\ws2_semantics_reference\scripts\deploy_ws2.ps1 -Connection "workplace_dev" -Phase all
#>
[CmdletBinding()]
param(
    [string]$Connection = "",
    [ValidateSet("auto", "snow", "snowsql")]
    [string]$Tool = "auto",
    [ValidateSet("all", "m1_utilisation", "m3_cross_domain")]
    [string]$Phase = "all",
    [int]$FromStep = 0,
    [int]$ToStep = 7,
    [switch]$AttachWs4,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Ws2Root    = Resolve-Path (Join-Path $PSScriptRoot "..")
$ConfigPath = Join-Path $Ws2Root "config\ws2_config.psd1"
$SqlRoot    = Join-Path $Ws2Root "sql"

if (-not (Test-Path $ConfigPath)) {
    throw "Missing configuration file: $ConfigPath"
}

$Config = Import-PowerShellDataFile -Path $ConfigPath
if ([string]::IsNullOrWhiteSpace($Connection)) {
    $Connection = $Config.DefaultConnection
}

if ($Phase -eq "m1_utilisation" -and $FromStep -eq 0 -and $ToStep -eq 7) {
    $FromStep = 0
    $ToStep   = 4
}
elseif ($Phase -eq "m3_cross_domain" -and $FromStep -eq 0 -and $ToStep -eq 7) {
    $FromStep = 5
    $ToStep   = 7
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

Write-Host "=== WS2 Semantics and Reference Deployer ===" -ForegroundColor Cyan
Write-Host "WS2 Root   : $Ws2Root"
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
    Write-Host "[DRY RUN] All WS2 SQL modules verified locally. No Snowflake commands executed." -ForegroundColor Yellow
    if ($AttachWs4) {
        $Ws4AttachSql = Join-Path (Split-Path $Ws2Root -Parent) "ws4_agents_search\sql\05_attach_ws2_semantic_views.sql"
        if (-not (Test-Path $Ws4AttachSql)) {
            throw "Missing WS4 attach script: $Ws4AttachSql"
        }
        Write-Host "[DRY RUN] -AttachWs4 verified: would run $Ws4AttachSql after WS2." -ForegroundColor Yellow
    }
    Write-Host "Note: Steps 00..07 run under ROLE_WS2_SEMANTICS on WH_WORKPLACE_APP_XS." -ForegroundColor Yellow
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
        Write-Host "  Option 1 (Fastest): Run ws2_semantics_reference/sql/00..07 in order in Snowsight Worksheets."
        Write-Host "  Option 2 (CLI):     Install Snowflake CLI (winget install Snowflake.SnowflakeCLI) and run 'snow connection add'."
        Write-Host "  See ws2_semantics_reference/docs/SNOWFLAKE_ISSUES_AND_FIXES.md for full instructions."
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
        throw "Execution failed for $relPath (exit code $LASTEXITCODE). Check ws2_semantics_reference/docs/SNOWFLAKE_ISSUES_AND_FIXES.md."
    }
    Write-Host "[OK] $relPath completed." -ForegroundColor Green
}

if ($AttachWs4) {
    $Ws4AttachSql = Join-Path (Split-Path $Ws2Root -Parent) "ws4_agents_search\sql\05_attach_ws2_semantic_views.sql"
    if (-not (Test-Path $Ws4AttachSql)) {
        throw "Missing WS4 attach script: $Ws4AttachSql"
    }
    Write-Host "--> Attaching WS2 Semantic Views to WS4 WORKPLACE_CONTEXT_AGENT ..." -ForegroundColor Cyan
    if ($SelectedTool -eq "snow") {
        & snow sql -c $Connection -f $Ws4AttachSql
    }
    else {
        & snowsql -c $Connection -f $Ws4AttachSql -o exit_on_error=true
    }
    if ($LASTEXITCODE -ne 0) {
        throw "WS4 attach failed (exit code $LASTEXITCODE)."
    }
    Write-Host "[OK] WS4 agent upgraded with WS2 Semantic Views." -ForegroundColor Green
}

Write-Host ""
Write-Host "WS2 deployment completed successfully. Next: run verify_ws2.ps1 and WS4 05_attach_ws2_semantic_views.sql." -ForegroundColor Green
