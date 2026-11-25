<#
.SYNOPSIS
    Sets the Windows Terminal background to the JWST image for the current period.

.DESCRIPTION
    The image is chosen from the DATE, not from a count of runs: the same
    period always maps to the same image. Running it often (at logon, daily,
    by hand) is harmless, and a PC that was off for weeks shows the right
    image the next time it runs.

.EXAMPLE
    .\rotate.ps1 -Status      # what's showing now, and what's next
.EXAMPLE
    .\rotate.ps1 -Next        # skip ahead one image (remembered)
.EXAMPLE
    .\rotate.ps1 -Previous    # go back one image (remembered)
#>
[CmdletBinding()]
param(
    [switch]$Next,
    [switch]$Previous,
    [switch]$Status,
    [ValidateSet('daily', 'semiweekly', 'weekly', 'monthly')]
    [string]$Period
)

. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-Path -LiteralPath $script:ConfigPath)) {
    throw "Not installed: $script:ConfigPath is missing. Run install.ps1 first."
}
$config = Read-JsonFile $script:ConfigPath
$images = @((Read-JsonFile (Join-Path $script:InstallDir 'data\images.json')).images)
if (-not $Period) { $Period = $config.period }

$state = if (Test-Path -LiteralPath $script:StatePath) { Read-JsonFile $script:StatePath } else { [pscustomobject]@{ offset = 0 } }
if ($Next -or $Previous) {
    $state.offset = [int]$state.offset + $(if ($Next) { 1 } else { -1 })
    Write-JsonFile $state $script:StatePath
}

# Which slot of the calendar are we in? (2024-01-01 was a Monday.)
$today = [datetime]::Today
$days = [int][math]::Floor(($today - [datetime]'2024-01-01').TotalDays)
$weekday = ([int]$today.DayOfWeek + 6) % 7          # Monday = 0 ... Sunday = 6
$slot = switch ($Period) {
    'daily'      { $days }
    'semiweekly' { [math]::Floor($days / 7) * 2 + [int]($weekday -ge 3) }   # Mon-Wed | Thu-Sun
    'weekly'     { [math]::Floor($days / 7) }
    'monthly'    { $today.Year * 12 + $today.Month }
}
$n = $images.Count
$index = ((([int]$slot + [int]$state.offset) % $n) + $n) % $n

# Use the first image from that point on whose file is actually on disk.
$pick = $null
for ($k = 0; $k -lt $n; $k++) {
    $candidate = $images[($index + $k) % $n]
    $file = Join-Path $script:ImagesDir ($candidate.id + '.jpg')
    if (Test-Path -LiteralPath $file) { $pick = $candidate; $index = ($index + $k) % $n; break }
}
if (-not $pick) { throw "No images found in $script:ImagesDir. Re-run install.ps1." }
$imagePath = (Join-Path $script:ImagesDir ($pick.id + '.jpg')).Replace('\', '/')

if ($Status) {
    $upcoming = $images[($index + 1) % $n]
    "Now  ($Period): $($pick.title)   [opacity $($pick.opacity)]"
    "Next ($Period): $($upcoming.title)"
    return
}

# Tell other tools (the Claude Code gauge) what's showing.
Write-JsonFile ([pscustomobject]@{ title = $pick.title; id = $pick.id }) $script:CurrentPath

$settingsPath = $config.settingsPath
if (-not $settingsPath -or -not (Test-Path -LiteralPath $settingsPath)) {
    Write-RotateLog 'skip: Windows Terminal settings not found'
    return
}
try {
    $settings = Read-JsonFile $settingsPath
} catch {
    # Never overwrite a file we couldn't read.
    Write-RotateLog "skip: could not parse Windows Terminal settings ($($_.Exception.Message))"
    return
}
$wtProfile = Find-WtProfile $settings $config.profileGuid
if (-not $wtProfile) {
    Write-RotateLog "skip: profile $($config.profileGuid) not found in Windows Terminal settings"
    return
}
$opacity = [double]$pick.opacity
if ($wtProfile.PSObject.Properties['backgroundImage'] -and $wtProfile.backgroundImage -eq $imagePath -and
    $wtProfile.PSObject.Properties['backgroundImageOpacity'] -and [double]$wtProfile.backgroundImageOpacity -eq $opacity) {
    return   # already showing: nothing to write
}
Set-JsonProperty $wtProfile 'backgroundImage' $imagePath
Set-JsonProperty $wtProfile 'backgroundImageOpacity' $opacity
Set-JsonProperty $wtProfile 'backgroundImageStretchMode' 'uniformToFill'

Copy-Item -LiteralPath $settingsPath -Destination "$settingsPath.dst-lastrotate" -Force
Write-JsonFile $settings $settingsPath
Write-RotateLog "set $($pick.id) ($($pick.title)), opacity $opacity"
"Background: $($pick.title)"
