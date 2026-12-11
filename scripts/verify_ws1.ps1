<#
.SYNOPSIS
    Runs the WS1 verification suite (90_verify_ws1.sql).
.EXAMPLE
    .\ws1_platform\scripts\verify_ws1.ps1 -DryRun
    .\ws1_platform\scripts\verify_ws1.ps1 -Connection "workplace_dev"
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

$RepoRoot   = Resolve-Path (Join-Path $PSScriptRoot "..\..")
$ConfigPath = Join-Path $RepoRoot "config\ws1_config.psd1"
$SqlRoot    = Join-Path $RepoRoot "ws1_platform\sql"

$Config = Import-PowerShellDataFile -Path $ConfigPath
if ([string]::IsNullOrWhiteSpace($Connection)) {
    $Connection = $Config.DefaultConnection
}

$VerifyFile = Join-Path $SqlRoot $Config.VerifySqlFile
if (-not (Test-Path $VerifyFile)) {
    throw "Missing verification SQL file: $VerifyFile"
}

Write-Host "=== WS1 Verification Runner ===" -ForegroundColor Cyan
Write-Host "Verification SQL: $VerifyFile"

if ($DryRun) {
    Write-Host "[DRY RUN] Verification script exists and is ready to execute in Snowsight or via snow/snowsql." -ForegroundColor Yellow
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
        Write-Host "[BLOCKED] Neither 'snow' nor 'snowsql' found in PATH. Run ws1_platform/sql/90_verify_ws1.sql in Snowsight." -ForegroundColor Red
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
