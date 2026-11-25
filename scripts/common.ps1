# Shared helpers for install.ps1, rotate.ps1 and uninstall.ps1.
# Works in Windows PowerShell 5.1 (Windows 10 and 11) and PowerShell 7.

$ErrorActionPreference = 'Stop'
# Numbers like 0.32 must serialize with a dot on every locale (e.g. de-DE uses a comma).
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
# Windows PowerShell 5.1 quirk: without this, ConvertTo-Json can write arrays as
# {"value":[...],"Count":n}, which would corrupt Windows Terminal's settings.
Remove-TypeData -TypeName System.Array -ErrorAction SilentlyContinue

$script:InstallDir = Join-Path $env:LOCALAPPDATA 'DeepSpaceTerminal'
$script:ImagesDir = Join-Path $script:InstallDir 'images'
$script:ConfigPath = Join-Path $script:InstallDir 'config.json'
$script:StatePath = Join-Path $script:InstallDir 'state.json'
$script:CurrentPath = Join-Path $script:InstallDir 'current.json'
$script:LogPath = Join-Path $script:InstallDir 'rotate.log'
$script:TaskName = 'Deep Space Terminal background'
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding $false

function Get-WtSettingsPath {
    # Store install, Preview, then unpackaged (winget portable / scoop).
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'),
        (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\settings.json')
    )
    foreach ($c in $candidates) { if (Test-Path -LiteralPath $c) { return $c } }
    return $null
}

function ConvertFrom-Jsonc([string]$Text) {
    # Windows Terminal allows comments and trailing commas (JSONC); Windows
    # PowerShell 5.1's ConvertFrom-Json does not. Strip both, leaving strings intact.
    $keepStrings = [System.Text.RegularExpressions.MatchEvaluator] {
        param($m) if ($m.Groups[1].Success) { $m.Groups[1].Value } else { '' }
    }
    $noComments = [regex]::Replace($Text, '("(?:\\.|[^"\\])*")|//[^\r\n]*|/\*[\s\S]*?\*/', $keepStrings)
    $noTrailing = [regex]::Replace($noComments, '("(?:\\.|[^"\\])*")|,(?=\s*[}\]])', $keepStrings)
    return ($noTrailing | ConvertFrom-Json)
}

function Read-JsonFile([string]$Path) {
    return ConvertFrom-Jsonc ([System.IO.File]::ReadAllText($Path))
}

function Write-JsonFile($Object, [string]$Path) {
    # Write to a temp file, then swap it in, so a reader (Windows Terminal
    # watches its settings file) never sees a half-written file.
    $json = $Object | ConvertTo-Json -Depth 64
    $tmp = "$Path.dst-tmp"
    [System.IO.File]::WriteAllText($tmp, $json, $script:Utf8NoBom)
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Set-JsonProperty($Object, [string]$Name, $Value) {
    if ($Object.PSObject.Properties[$Name]) { $Object.$Name = $Value }
    else { $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
}

function Get-WtProfileList($Settings) {
    # Current format: profiles = { defaults, list }. Very old format: profiles = [ ... ].
    if ($Settings.profiles -is [array]) { return $Settings.profiles }
    return @($Settings.profiles.list)
}

function Find-WtProfile($Settings, [string]$Guid) {
    foreach ($p in (Get-WtProfileList $Settings)) {
        if ($p.guid -and $p.guid.ToLowerInvariant() -eq $Guid.ToLowerInvariant()) { return $p }
    }
    return $null
}

function Write-RotateLog([string]$Message) {
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8
    # keep the log small
    $lines = @(Get-Content -LiteralPath $script:LogPath)
    if ($lines.Count -gt 300) { $lines[-200..-1] | Set-Content -LiteralPath $script:LogPath -Encoding UTF8 }
}
