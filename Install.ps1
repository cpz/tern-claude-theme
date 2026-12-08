#Requires -Version 7.0
[CmdletBinding()]
param([string] $ConfigDir = $env:TERN_CONFIG_DIR)

$ErrorActionPreference = 'Stop'
if (-not $ConfigDir) {
    if ($IsWindows) { $ConfigDir = Join-Path $env:APPDATA 'Tern' }
    elseif ($IsMacOS) { $ConfigDir = Join-Path $HOME 'Library/Application Support/Tern' }
    elseif ($env:XDG_CONFIG_HOME) { $ConfigDir = Join-Path $env:XDG_CONFIG_HOME 'tern' }
    else { $ConfigDir = Join-Path $HOME '.config/tern' }
}
$ConfigDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigDir)
$settingsFile = Join-Path $ConfigDir 'settings.json'
$settings = [ordered]@{}
if (Test-Path -LiteralPath $settingsFile -PathType Leaf) {
    $settings = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json -AsHashtable
    if ($settings -isnot [System.Collections.IDictionary]) {
        throw "Expected a JSON object in $settingsFile."
    }
}

$preset = [ordered]@{
    theme_light = 'claude-code'
    theme_dark = 'claude-code-dark'
    layout = 'Rail'
    tabs = 'Vertical'
    surface_chat = 'Reader'
    surface_fold_work = $true
    surface_fold_thinking = $true
}
$changed = $false
foreach ($key in $preset.Keys) {
    if ($settings[$key] -cne $preset[$key]) {
        $settings[$key] = $preset[$key]
        $changed = $true
    }
}

$themeDir = Join-Path $ConfigDir 'themes'
[IO.Directory]::CreateDirectory($themeDir) | Out-Null
foreach ($file in 'claude-code.css', 'claude-code-dark.css') {
    [IO.File]::Copy((Join-Path $PSScriptRoot "themes/$file"), (Join-Path $themeDir $file), $true)
}
if ($changed) {
    $temporary = Join-Path $ConfigDir ('.claude-theme-' + [Guid]::NewGuid().ToString('N') + '.json')
    try {
        $json = ConvertTo-Json -InputObject $settings -Depth 100 -WarningAction Stop
        [IO.File]::WriteAllText($temporary, $json + [Environment]::NewLine)
        [IO.File]::Move($temporary, $settingsFile, $true)
    }
    finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
}
Write-Output "Installed Claude themes and workspace settings in $ConfigDir. Restart Tern or run Reload settings."
