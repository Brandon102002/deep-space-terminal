<#
.SYNOPSIS
    Installs Deep Space Terminal: a space theme for Windows Terminal with
    rotating James Webb Space Telescope backgrounds, and the "oxygen" context
    gauge for Claude Code.

.DESCRIPTION
    Safe to re-run (it updates in place). What it changes, all reversible with
    uninstall.ps1:
      * copies its scripts to %LOCALAPPDATA%\DeepSpaceTerminal and downloads
        the JWST images (about 30 MB) there from ESA/Webb;
      * Windows Terminal: adds a "Deep Space" color scheme and sets ONE
        profile's colors, font and background (your default profile unless
        you pass -ProfileGuid). A timestamped backup of settings.json is
        made first;
      * a per-user scheduled task that rotates the background (at logon and
        daily at 09:00, catching up if the PC was off);
      * Claude Code (if installed): adds this repo as a plugin marketplace
        and installs the "oxygen" plugin for your user.

.PARAMETER ProfileGuid
    The Windows Terminal profile to theme. Default: your default profile.
.PARAMETER Period
    How often the background changes: daily, semiweekly (Mon + Thu, the
    default), weekly or monthly.
.PARAMETER NoSchedule
    Don't create the scheduled task (run scripts\rotate.ps1 yourself).
.PARAMETER NoClaude
    Don't install the Claude Code plugin.
.PARAMETER NoTerminal
    Don't change Windows Terminal (e.g. if you only want the Claude plugin).
.PARAMETER Marketplace
    Where Claude Code installs the plugin from. Default: this GitHub repo.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install.ps1
#>
[CmdletBinding()]
param(
    [string]$ProfileGuid,
    [ValidateSet('daily', 'semiweekly', 'weekly', 'monthly')]
    [string]$Period = 'semiweekly',
    [switch]$NoSchedule,
    [switch]$NoClaude,
    [switch]$NoTerminal,
    [string]$Marketplace = 'Brandon102002/deep-space-terminal'
)

. (Join-Path $PSScriptRoot 'scripts\common.ps1')

function Step([string]$Text) { Write-Host "`n== $Text" -ForegroundColor Cyan }
function Ok([string]$Text) { Write-Host "   $Text" -ForegroundColor Green }
function Note([string]$Text) { Write-Host "   $Text" -ForegroundColor Yellow }

if ($env:OS -ne 'Windows_NT') { throw 'Deep Space Terminal is for Windows 10 and 11.' }

# ---------------------------------------------------------------------------
Step 'Copying files'
New-Item -ItemType Directory -Force -Path $script:InstallDir, $script:ImagesDir,
    (Join-Path $script:InstallDir 'scripts'), (Join-Path $script:InstallDir 'data') | Out-Null
Copy-Item -Path (Join-Path $PSScriptRoot 'scripts\*.ps1') -Destination (Join-Path $script:InstallDir 'scripts') -Force
Copy-Item -Path (Join-Path $PSScriptRoot 'data\*.json') -Destination (Join-Path $script:InstallDir 'data') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'uninstall.ps1') -Destination $script:InstallDir -Force
Ok "Installed to $script:InstallDir"

# ---------------------------------------------------------------------------
Step 'Downloading JWST images from ESA/Webb (skips ones already downloaded)'
$catalog = Read-JsonFile (Join-Path $PSScriptRoot 'data\images.json')
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$oldProgress = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'   # much faster in PS 5.1
$got = 0; $failed = @()
foreach ($img in $catalog.images) {
    $dest = Join-Path $script:ImagesDir ($img.id + '.jpg')
    if (Test-Path -LiteralPath $dest) { $got++; continue }
    $tmp = "$dest.part"
    try {
        Invoke-WebRequest -Uri ($catalog.source.Replace('{id}', $img.id)) -OutFile $tmp -UseBasicParsing -TimeoutSec 120
        $bytes = [System.IO.File]::ReadAllBytes($tmp)
        # Only accept a real JPEG of plausible size (not an HTML error page).
        if ($bytes.Length -lt 50KB -or $bytes[0] -ne 0xFF -or $bytes[1] -ne 0xD8 -or $bytes[2] -ne 0xFF) {
            throw 'not a JPEG'
        }
        Move-Item -LiteralPath $tmp -Destination $dest -Force
        $got++
        Write-Host ("   [{0,2}/{1}] {2}" -f $got, $catalog.images.Count, $img.title)
    } catch {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        $failed += $img.id
    }
}
$ProgressPreference = $oldProgress
Ok "$got of $($catalog.images.Count) images ready"
if ($failed) { Note "Couldn't download: $($failed -join ', '). Re-run install.ps1 later to retry; rotation skips them." }

# ---------------------------------------------------------------------------
$settingsPath = $null
$previous = $null
if (-not $NoTerminal) {
    Step 'Theming Windows Terminal'
    $settingsPath = Get-WtSettingsPath
    if (-not $settingsPath) {
        Note 'Windows Terminal not found (or never started). Install it, open it once, then re-run:'
        Note '    winget install Microsoft.WindowsTerminal'
    } else {
        $settings = Read-JsonFile $settingsPath
        if (-not $ProfileGuid) { $ProfileGuid = $settings.defaultProfile }
        $wtProfile = Find-WtProfile $settings $ProfileGuid
        if (-not $wtProfile) { throw "Profile $ProfileGuid not found in $settingsPath" }

        $backup = '{0}.before-deep-space-{1}' -f $settingsPath, (Get-Date -Format 'yyyyMMdd-HHmmss')
        Copy-Item -LiteralPath $settingsPath -Destination $backup
        Ok "Backup: $backup"

        # Remember what we overwrite (only on the first install) so uninstall can restore it.
        $wanted = [ordered]@{
            colorScheme                = 'Deep Space'
            backgroundImageStretchMode = 'uniformToFill'
            opacity                    = 94
            useAcrylic                 = $true
            cursorShape                = 'bar'
            padding                    = '10, 8, 10, 8'
            font                       = [pscustomobject]@{ face = 'Cascadia Code'; size = 12 }
            backgroundImage            = $null   # set by rotate.ps1
            backgroundImageOpacity     = $null   # set by rotate.ps1
        }
        $oldConfig = if (Test-Path -LiteralPath $script:ConfigPath) { Read-JsonFile $script:ConfigPath } else { $null }
        if ($oldConfig -and $oldConfig.previous -and $oldConfig.profileGuid -eq $ProfileGuid) {
            $previous = $oldConfig.previous
        } else {
            $previous = [ordered]@{}
            foreach ($key in $wanted.Keys) {
                $previous[$key] = if ($wtProfile.PSObject.Properties[$key]) { $wtProfile.$key } else { '__absent__' }
            }
        }
        foreach ($key in $wanted.Keys) {
            if ($null -ne $wanted[$key]) { Set-JsonProperty $wtProfile $key $wanted[$key] }
        }

        $scheme = Read-JsonFile (Join-Path $PSScriptRoot 'data\deep-space-scheme.json')
        $schemes = @()
        if ($settings.PSObject.Properties['schemes']) { $schemes = @($settings.schemes | Where-Object { $_.name -ne 'Deep Space' }) }
        Set-JsonProperty $settings 'schemes' (@($schemes) + $scheme)

        Write-JsonFile $settings $settingsPath
        Ok "Themed profile '$($wtProfile.name)' ($ProfileGuid)"
    }
}

# ---------------------------------------------------------------------------
Write-JsonFile ([pscustomobject]@{
        settingsPath = $settingsPath
        profileGuid  = $ProfileGuid
        period       = $Period
        previous     = $previous
    }) $script:ConfigPath
if (-not (Test-Path -LiteralPath $script:StatePath)) { Write-JsonFile ([pscustomobject]@{ offset = 0 }) $script:StatePath }

Step 'Setting the first background'
& (Join-Path $script:InstallDir 'scripts\rotate.ps1') | ForEach-Object { Ok $_ }
& (Join-Path $script:InstallDir 'scripts\rotate.ps1') -Status | ForEach-Object { Ok $_ }

# ---------------------------------------------------------------------------
if (-not $NoSchedule) {
    Step 'Scheduling the rotation'
    $rotate = Join-Path $script:InstallDir 'scripts\rotate.ps1'
    # -ExecutionPolicy Bypass applies to this one process only: it lets the task
    # run on PCs whose policy is Restricted (the Windows client default).
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$rotate`""
    $triggers = @(
        (New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"),
        (New-ScheduledTaskTrigger -Daily -At 9am)
    )
    $taskSettings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries `
        -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    Register-ScheduledTask -TaskName $script:TaskName -Action $action -Trigger $triggers `
        -Settings $taskSettings -Force -Description 'Rotates the Windows Terminal background through JWST images (Deep Space Terminal).' | Out-Null
    Ok "Task '$script:TaskName': at logon and daily 09:00 ($Period changes)"
}

# ---------------------------------------------------------------------------
if (-not $NoClaude) {
    Step 'Installing the Claude Code plugin (oxygen)'
    if (Get-Command claude -ErrorAction SilentlyContinue) {
        & claude plugin marketplace add $Marketplace 2>&1 | ForEach-Object { Write-Host "   $_" }
        & claude plugin install 'oxygen@deep-space-terminal' --scope user 2>&1 | ForEach-Object { Write-Host "   $_" }
        if ($LASTEXITCODE -eq 0) { Ok 'Installed for your user: every Claude Code session loads it.' }
        else { Note "Plugin install didn't finish; in Claude Code run: /plugin install oxygen --marketplace $Marketplace" }
    } else {
        Note "Claude Code not found. Later, in Claude Code run: /plugin install oxygen --marketplace $Marketplace"
    }
}

Step 'Done'
Ok 'Open a new Windows Terminal tab to see everything.'
Ok 'Optional: in Claude Code, /theme -> a "dark (ANSI colors)" option makes Claude use the Deep Space palette.'
Ok "Optional: VS Code terminal colors: see $(Join-Path $PSScriptRoot 'vscode\terminal-colors.jsonc')"
Ok "Status / skip:  $(Join-Path $script:InstallDir 'scripts\rotate.ps1') -Status | -Next | -Previous"
Ok "Uninstall:      $(Join-Path $script:InstallDir 'uninstall.ps1')"
