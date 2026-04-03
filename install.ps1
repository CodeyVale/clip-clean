# ClipClean Installer
# Usage:  irm https://raw.githubusercontent.com/<you>/clip-clean/main/install.ps1 | iex
#   or:   powershell -ExecutionPolicy Bypass -File install.ps1
#
# Local install: all files stay in the same folder as this script.
# Remote install (irm|iex): files go to %LOCALAPPDATA%\ClipClean\.
# Re-run to upgrade (preserves config).

$ErrorActionPreference = 'Stop'
$TaskName = 'ClipClean'

# -- Determine install directory -----------------------------------------------
# If run from a file -> use that directory; if piped (irm|iex) -> fallback
if ($PSScriptRoot -and (Test-Path $PSScriptRoot)) {
    $InstallDir = $PSScriptRoot
} else {
    $InstallDir = Join-Path $env:LOCALAPPDATA 'ClipClean'
}
$DaemonPath = Join-Path $InstallDir 'clip-daemon.ps1'
$ConfigPath = Join-Path $InstallDir 'config.json'
$UninstPath = Join-Path $InstallDir 'uninstall.ps1'

# -- 1. Stop existing daemon -------------------------------------
Write-Host '[1/5] Stopping existing daemon ...' -ForegroundColor DarkGray
try {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*clip-daemon*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
} catch {}
Start-Sleep -Milliseconds 500

# -- 2. Create install directory ----------------------------------
Write-Host '[2/5] Installing to' $InstallDir '...' -ForegroundColor DarkGray
if (-not (Test-Path $InstallDir)) {
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
}

# -- 3. Write daemon script --------------------------------------
Write-Host '[3/5] Writing daemon ...' -ForegroundColor DarkGray

$daemonCode = @'
# clip-daemon.ps1 - ClipClean background service
# Auto-cleans terminal line wraps from clipboard on every copy.
# Config: config.json in the same directory.

# -- Read config --------------------------------------------------
$configPath = Join-Path $PSScriptRoot 'config.json'
$pollingMs              = 300
$collapseMultipleSpaces = $true
$smartCJK               = $true

if (Test-Path $configPath) {
    try {
        $cfg = Get-Content $configPath -Raw -ErrorAction Stop | ConvertFrom-Json
        if ($null -ne $cfg.pollingIntervalMs -and [int]$cfg.pollingIntervalMs -gt 0) {
            $pollingMs = [int]$cfg.pollingIntervalMs
        }
        if ($cfg.enabled -eq $false) {
            exit 0
        }
        if ($cfg.collapseMultipleSpaces -eq $false) { $collapseMultipleSpaces = $false }
        if ($cfg.smartCJK -eq $false)               { $smartCJK = $false }
    } catch {}
}

# -- Cleaning function --------------------------------------------
function Clean-CliText([string]$raw) {
    # Normalize whitespace
    $raw = $raw -replace '\u00A0', ' '
    $raw = $raw -replace "`r`n", "`n"
    $raw = $raw -replace "`r", "`n"

    # Split into paragraph blocks (blank line = paragraph boundary)
    $paragraphs = [regex]::Split($raw, '\n[ \t]*\n')

    $output = @()

    foreach ($para in $paragraphs) {
        $para = $para.Trim()
        if ($para -eq '') { continue }

        $lines  = $para -split "`n"
        $inCode = $false
        $resultLines = @()
        $current     = ''

        foreach ($line in $lines) {
            $trimmed = $line -replace '^\s+', '' -replace '\s+$', ''

            # Code fence
            if ($trimmed -match '^```') {
                if ($current -ne '') { $resultLines += $current; $current = '' }
                $resultLines += $trimmed
                $inCode = -not $inCode
                continue
            }
            if ($inCode) { $resultLines += $line; continue }

            # Skip empty lines inside a block
            if ($trimmed -eq '') { continue }

            # Structural starts: list / heading / blockquote / hr
            $isStructural = (
                $trimmed -match '^[-*\u2022]\s' -or
                $trimmed -match '^\d+[.)]\s'    -or
                $trimmed -match '^>\s?'         -or
                $trimmed -match '^#{1,6}\s'     -or
                $trimmed -match '^[-*_]{3,}$'
            )

            if ($isStructural) {
                if ($current -ne '') { $resultLines += $current }
                $current = $trimmed
            }
            else {
                if ($current -ne '') {
                    $lastChar  = $current[-1]
                    $firstChar = $trimmed[0]
                    $cjk = '[\u4e00-\u9fff\u3400-\u4dbf\u3000-\u303f\uff00-\uffef]'
                    if ($smartCJK -and (($lastChar -match $cjk) -or ($firstChar -match $cjk))) {
                        $current += $trimmed
                    }
                    else {
                        $current += ' ' + $trimmed
                    }
                }
                else {
                    $current = $trimmed
                }
            }
        }
        if ($current -ne '') { $resultLines += $current }

        $output += ($resultLines -join "`r`n")
    }

    $result = ($output -join "`r`n`r`n").Trim()
    if ($collapseMultipleSpaces) {
        $result = $result -replace '[ \t]{2,}', ' '
    }
    return $result
}

# -- Main loop ----------------------------------------------------
$lastHash = ''
$sha = [System.Security.Cryptography.SHA256]::Create()

function Get-TextHash([string]$t) {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($t)
    return [System.BitConverter]::ToString($sha.ComputeHash($bytes))
}

while ($true) {
    Start-Sleep -Milliseconds $pollingMs

    try { $text = Get-Clipboard -Raw -ErrorAction SilentlyContinue } catch { continue }
    if (-not $text) { continue }

    $hash = Get-TextHash $text
    if ($hash -eq $lastHash) { continue }

    $cleaned     = Clean-CliText $text
    $cleanedHash = Get-TextHash $cleaned
    $lastHash    = $cleanedHash

    if ($cleaned -ne $text) {
        Set-Clipboard -Value $cleaned
    }
    else {
        $lastHash = $hash
    }
}
'@

Set-Content -Path $DaemonPath -Value $daemonCode -Encoding UTF8 -Force

# -- 3b. Write config (preserve existing) ------------------------
if (-not (Test-Path $ConfigPath)) {
    $defaultConfigJson = @'
{
    "pollingIntervalMs": 300,
    "enabled": true,
    "collapseMultipleSpaces": true,
    "smartCJK": true
}
'@
    Set-Content -Path $ConfigPath -Value $defaultConfigJson -Encoding UTF8
}

# -- 3c. Write uninstall script -----------------------------------
$uninstallCode = @"
# ClipClean Uninstaller
`$ErrorActionPreference = 'SilentlyContinue'
Write-Host 'Stopping daemon ...'
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { `$_.CommandLine -like '*clip-daemon*' } |
    ForEach-Object { Stop-Process -Id `$_.ProcessId -Force }
Start-Sleep -Milliseconds 500
Write-Host 'Removing scheduled task ...'
Unregister-ScheduledTask -TaskName 'ClipClean' -Confirm:`$false
Write-Host 'ClipClean uninstalled.' -ForegroundColor Green
Write-Host 'Files remain in: $InstallDir  (delete manually if needed)'
"@
Set-Content -Path $UninstPath -Value $uninstallCode -Encoding UTF8 -Force

# -- 4. Register scheduled task (idempotent) ----------------------
Write-Host '[4/5] Registering auto-start task ...' -ForegroundColor DarkGray

Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue

$action = New-ScheduledTaskAction `
    -Execute 'powershell.exe' `
    -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$DaemonPath`""

$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME

$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero)

$principal = New-ScheduledTaskPrincipal `
    -UserId $env:USERNAME `
    -LogonType Interactive `
    -RunLevel Limited

Register-ScheduledTask `
    -TaskName    $TaskName `
    -Action      $action `
    -Trigger     $trigger `
    -Settings    $settings `
    -Principal   $principal `
    -Description 'ClipClean - auto-clean terminal line wraps from clipboard' |
    Out-Null

# -- 5. Start now -------------------------------------------------
Write-Host '[5/5] Starting daemon ...' -ForegroundColor DarkGray
Start-ScheduledTask -TaskName $TaskName

# -- Done ---------------------------------------------------------
Write-Host ''
Write-Host '=== ClipClean installed ===' -ForegroundColor Green
Write-Host ''
Write-Host "  Location  : $InstallDir"
Write-Host "  Config    : $ConfigPath"
Write-Host "  Status    : Running"
Write-Host ''
Write-Host '  Edit config.json to change polling interval (default 300ms).'
Write-Host "  Uninstall : powershell -File `"$UninstPath`""
Write-Host ''
