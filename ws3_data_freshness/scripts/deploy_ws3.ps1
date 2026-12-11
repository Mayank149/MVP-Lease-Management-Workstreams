<#
.SYNOPSIS
    Modular PowerShell deployment runner for WS3 (Data and Freshness).
.DESCRIPTION
    Validates and executes WS3 SQL modules in deterministic order using Snowflake CLI
    (`snow`) or SnowSQL (`snowsql`). Supports -DryRun for offline validation, step
    ranges, and optional stage file upload from sample_data/extracted.
.EXAMPLE
    .\ws3_data_freshness\scripts\deploy_ws3.ps1 -DryRun
    .\ws3_data_freshness\scripts\deploy_ws3.ps1 -Connection "workplace_dev" -FromStep 1 -ToStep 8 -IncludeDataUpload
#>
[CmdletBinding()]
param(
    [string]$Connection = "",
    [ValidateSet("auto", "snow", "snowsql")]
    [string]$Tool = "auto",
    [int]$FromStep = 0,
    [int]$ToStep = 8,
    [switch]$IncludeDataUpload,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Ws3Root    = Resolve-Path (Join-Path $PSScriptRoot "..")
$RepoRoot   = Resolve-Path (Join-Path $Ws3Root "..")
$ConfigPath = Join-Path $Ws3Root "config\ws3_config.psd1"
$SqlRoot    = Join-Path $Ws3Root "sql"

if (-not (Test-Path $ConfigPath)) {
    throw "Missing configuration file: $ConfigPath"
}

$Config = Import-PowerShellDataFile -Path $ConfigPath
if ([string]::IsNullOrWhiteSpace($Connection)) {
    $Connection = $Config.DefaultConnection
}

$SampleDir = Join-Path $RepoRoot $Config.SampleDataDir

$FilesToRun = New-Object System.Collections.Generic.List[string]
foreach ($relPath in $Config.CoreSqlFiles) {
    if ($relPath -match '^(\d+)') {
        $stepNum = [int]$Matches[1]
        if ($stepNum -ge $FromStep -and $stepNum -le $ToStep) {
            $FilesToRun.Add($relPath)
        }
    }
}

Write-Host "=== WS3 Data and Freshness Deployer ===" -ForegroundColor Cyan
Write-Host "WS3 Root   : $Ws3Root"
Write-Host "Connection : $Connection"
Write-Host "Steps      : $FromStep .. $ToStep (IncludeDataUpload=$IncludeDataUpload, DryRun=$DryRun)"
Write-Host ""

foreach ($relPath in $FilesToRun) {
    $fullPath = Join-Path $SqlRoot $relPath
    if (-not (Test-Path $fullPath)) {
        throw "Missing SQL module: $fullPath"
    }
    $lineCount = (Get-Content -Path $fullPath | Measure-Object -Line).Lines
    Write-Host ("  [READY] {0,-42} ({1} lines)" -f $relPath, $lineCount) -ForegroundColor Gray
}

if ($DryRun) {
    Write-Host ""
    Write-Host "[DRY RUN] All WS3 SQL modules verified locally. No Snowflake commands executed." -ForegroundColor Yellow
    Write-Host "Note: Upload files from '$SampleDir' to @STG_WS3_CSV_FILES & @STG_WS3_LEASE_DOCS before step 03." -ForegroundColor Yellow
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
        Write-Host "  Option 1 (Fastest): Run ws3_data_freshness/sql/00..08 in Snowsight Worksheets (upload sample CSV/PDF files via Snowsight Stages UI before step 03)."
        Write-Host "  Option 2 (CLI):     Install Snowflake CLI (winget install Snowflake.SnowflakeCLI) and run 'snow connection add'."
        Write-Host "  See ws3_data_freshness/docs/SNOWFLAKE_ISSUES_AND_FIXES.md for full instructions."
        exit 1
    }
}

function Invoke-SnowflakeFile {
    param([string]$FilePath)
    if ($SelectedTool -eq "snow") {
        & snow sql -c $Connection -f $FilePath
    }
    else {
        & snowsql -c $Connection -f $FilePath -o exit_on_error=true
    }
    if ($LASTEXITCODE -ne 0) {
        throw "Execution failed for $FilePath (exit code $LASTEXITCODE)."
    }
}

foreach ($relPath in $FilesToRun) {
    if ($IncludeDataUpload -and $relPath -eq "03_load_raw_sample_data.sql") {
        if (-not (Test-Path $SampleDir)) {
            throw "Sample data directory not found: $SampleDir"
        }
        Write-Host "--> Uploading sample CSV & PDF files from $SampleDir ..." -ForegroundColor Cyan
        $csvPattern = (Join-Path $SampleDir "*.csv") -replace '\\', '/'
        $pdfPattern = (Join-Path $SampleDir "*.pdf") -replace '\\', '/'
        $putSql = @"
USE ROLE ROLE_WS3_DATA;
USE WAREHOUSE WH_WORKPLACE_ETL_XS;
PUT 'file://$csvPattern' @WORKPLACE_DEV.RAW.STG_WS3_CSV_FILES AUTO_COMPRESS=FALSE OVERWRITE=TRUE;
PUT 'file://$pdfPattern' @WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS AUTO_COMPRESS=FALSE OVERWRITE=TRUE;
"@
        if ($SelectedTool -eq "snow") {
            & snow sql -c $Connection -q $putSql
        }
        else {
            & snowsql -c $Connection -q $putSql -o exit_on_error=true
        }
        if ($LASTEXITCODE -ne 0) {
            throw "Stage upload failed (exit code $LASTEXITCODE)."
        }
    }

    $fullPath = Join-Path $SqlRoot $relPath
    Write-Host "--> Executing $relPath ..." -ForegroundColor Cyan
    Invoke-SnowflakeFile -FilePath $fullPath
    Write-Host "[OK] $relPath completed." -ForegroundColor Green
}

Write-Host ""
Write-Host "WS3 deployment completed successfully. Next: run verify_ws3.ps1." -ForegroundColor Green
