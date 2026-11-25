<#
.SYNOPSIS
    Removes Deep Space Terminal and restores the Windows Terminal settings it changed.

.DESCRIPTION
    * deletes the scheduled task;
    * puts back the exact profile values install.ps1 replaced (keys it added
      are removed) and drops the "Deep Space" scheme if no other profile uses it;
    * uninstalls the Claude Code plugin and removes its marketplace;
    * deletes %LOCALAPPDATA%\DeepSpaceTerminal (images included) unless -KeepFiles.
    A backup of settings.json is made before it is changed.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\DeepSpaceTerminal\uninstall.ps1"
#>
[CmdletBinding()]
param([switch]$KeepFiles, [switch]$KeepClaudePlugin)

$here = $PSScriptRoot
$common = @((Join-Path $here 'scripts\common.ps1'), (Join-Path $env:LOCALAPPDATA 'DeepSpaceTerminal\scripts\common.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $common) { throw 'common.ps1 not found: nothing to uninstall?' }
. $common

if (Get-ScheduledTask -TaskName $script:TaskName -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $script:TaskName -Confirm:$false
    Write-Host "Removed scheduled task '$script:TaskName'"
}

if (Test-Path -LiteralPath $script:ConfigPath) {
    $config = Read-JsonFile $script:ConfigPath
    if ($config.settingsPath -and (Test-Path -LiteralPath $config.settingsPath) -and $config.previous) {
        $settings = Read-JsonFile $config.settingsPath
        $wtProfile = Find-WtProfile $settings $config.profileGuid
        if ($wtProfile) {
            Copy-Item -LiteralPath $config.settingsPath -Destination ('{0}.before-deep-space-uninstall-{1}' -f $config.settingsPath, (Get-Date -Format 'yyyyMMdd-HHmmss'))
            foreach ($prop in $config.previous.PSObject.Properties) {
                if ($prop.Value -is [string] -and $prop.Value -eq '__absent__') {
                    $wtProfile.PSObject.Properties.Remove($prop.Name)
                } else {
                    Set-JsonProperty $wtProfile $prop.Name $prop.Value
                }
            }
            $stillUsed = @(Get-WtProfileList $settings | Where-Object { $_.PSObject.Properties['colorScheme'] -and $_.colorScheme -eq 'Deep Space' })
            if (-not $stillUsed -and $settings.PSObject.Properties['schemes']) {
                $settings.schemes = @($settings.schemes | Where-Object { $_.name -ne 'Deep Space' })
            }
            Write-JsonFile $settings $config.settingsPath
            Write-Host "Restored Windows Terminal profile '$($wtProfile.name)'"
        }
    }
}

if (-not $KeepClaudePlugin -and (Get-Command claude -ErrorAction SilentlyContinue)) {
    & claude plugin uninstall 'oxygen@deep-space-terminal' --scope user 2>&1 | ForEach-Object { Write-Host "  $_" }
    & claude plugin marketplace remove 'deep-space-terminal' 2>&1 | ForEach-Object { Write-Host "  $_" }
}

if (-not $KeepFiles) {
    # This script may live inside the folder it deletes; PowerShell has already read it.
    Remove-Item -LiteralPath $script:InstallDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "Deleted $script:InstallDir"
}
Write-Host 'Deep Space Terminal removed.'
