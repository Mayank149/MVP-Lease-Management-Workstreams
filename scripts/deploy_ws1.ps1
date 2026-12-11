<#
.SYNOPSIS
    Modular PowerShell deployment runner for WS1 (Platform and Access).
.DESCRIPTION
    Executes WS1 SQL modules in deterministic order using Snowflake CLI (`snow`)
    or SnowSQL (`snowsql`). Supports -DryRun for offline validation, step ranges,
    and optional M3 extensions.
.EXAMPLE
    .\ws1_platform\scripts\deploy_ws1.ps1 -DryRun
    .\ws1_platform\scripts\deploy_ws1.ps1 -Connection "workplace_dev"
    .\ws1_platform\scripts\deploy_ws1.ps1 -Connection "workplace_dev" -FromStep 3 -ToStep 7
#>
[CmdletBinding()]
param(
    [string]$Connection = "",
    [ValidateSet("auto", "snow", "snowsql")]
    [string]$Tool = "auto",
    [int]$FromStep = 0,
    [int]$ToStep = 7,
    [switch]$IncludeM3,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot   = Resolve-Path (Join-Path $PSScriptRoot "..\..")
$ConfigPath = Join-Path $RepoRoot "config\ws1_config.psd1"
$SqlRoot    = Join-Path $RepoRoot "ws1_platform\sql"

if (-not (Test-Path $ConfigPath)) {
    throw "Missing configuration file: $ConfigPath"
}

$Config = Import-PowerShellDataFile -Path $ConfigPath
if ([string]::IsNullOrWhiteSpace($Connection)) {
    $Connection = $Config.DefaultConnection
}

# Build ordered execution list
$FilesToRun = New-Object System.Collections.Generic.List[string]
foreach ($relPath in $Config.CoreSqlFiles) {
    $fileName = Split-Path $relPath -Leaf
    if ($fileName -match '^(\d+)') {
        $stepNum = [int]$Matches[1]
        if ($stepNum -ge $FromStep -and $stepNum -le $ToStep) {
            $FilesToRun.Add($relPath)
        }
    }
}

if ($IncludeM3) {
    foreach ($relPath in $Config.OptionalM3SqlFiles) {
        $FilesToRun.Add($relPath)
    }
}

Write-Host "=== WS1 Platform and Access Deployer ===" -ForegroundColor Cyan
Write-Host "Repo Root  : $RepoRoot"
Write-Host "Connection : $Connection"
Write-Host "Steps      : $FromStep .. $ToStep (IncludeM3=$IncludeM3, DryRun=$DryRun)"
Write-Host ""

# Validate all SQL files exist before executing anything
foreach ($relPath in $FilesToRun) {
    $fullPath = Join-Path $SqlRoot $relPath
    if (-not (Test-Path $fullPath)) {
        throw "Missing SQL module: $fullPath"
    }
    $lineCount = (Get-Content -Path $fullPath | Measure-Object -Line).Lines
    Write-Host ("  [READY] {0,-38} ({1} lines)" -f $relPath, $lineCount) -ForegroundColor Gray
}

if ($DryRun) {
    Write-Host ""
    Write-Host "[DRY RUN] All SQL modules verified locally. No Snowflake commands executed." -ForegroundColor Yellow
    Write-Host "To deploy in Snowsight manually, run the listed SQL files in order." -ForegroundColor Yellow
    exit 0
}

# Detect Snowflake CLI or SnowSQL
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
        Write-Host "  Option 1 (Fastest): Open Snowsight Worksheets and run ws1_platform/sql/00..07 in order."
        Write-Host "  Option 2 (CLI):     Install Snowflake CLI (`pip install snowflake-cli` or winget) and run `snow connection add`."
        Write-Host "  See ws1_platform/docs/SNOWFLAKE_ISSUES_AND_FIXES.md for full instructions."
        exit 1
    }
}

Write-Host ""
Write-Host "Using CLI tool: $SelectedTool" -ForegroundColor Green

foreach ($relPath in $FilesToRun) {
    $fullPath = Join-Path $SqlRoot $relPath
    Write-Host ""
    Write-Host "--> Executing $relPath ..." -ForegroundColor Cyan

    if ($SelectedTool -eq "snow") {
        & snow sql -c $Connection -f $fullPath
    }
    else {
        & snowsql -c $Connection -f $fullPath -o exit_on_error=true
    }

    if ($LASTEXITCODE -ne 0) {
        Write-Host "[FAILED] $relPath exited with code $LASTEXITCODE." -ForegroundColor Red
        Write-Host "Check ws1_platform/docs/SNOWFLAKE_ISSUES_AND_FIXES.md for remediation steps." -ForegroundColor Yellow
        exit $LASTEXITCODE
    }
    Write-Host "[OK] $relPath completed." -ForegroundColor Green
}

Write-Host ""
Write-Host "WS1 deployment completed successfully. Next: run verify_ws1.ps1." -ForegroundColor Green
