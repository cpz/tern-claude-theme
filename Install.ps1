#Requires -Version 7.0
[CmdletBinding()]
param(
    [string] $ConfigDir = $env:TERN_CONFIG_DIR,
    [ValidateSet('Code', 'Chat')] [string] $Workspace = 'Code',
    [string] $OmpAgentDir
)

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

$theme = "claude-$($Workspace.ToLowerInvariant())"
$preset = [ordered]@{
    theme_light = $theme
    theme_dark = "$theme-dark"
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

$widgets = @($settings['widgets'] | Where-Object { $null -ne $_ })
$missingWidgets = foreach ($id in 'claude-projects/new', 'claude-projects/widget-bar') {
    if (-not ($widgets | Where-Object { $_.id -ceq $id })) { [ordered]@{ id = $id } }
}
if ($missingWidgets) {
    $settings['widgets'] = @($missingWidgets) + $widgets
    $changed = $true
}

$themeDir = Join-Path $ConfigDir 'themes'
[IO.Directory]::CreateDirectory($themeDir) | Out-Null
foreach ($file in 'claude-code.css', 'claude-code-dark.css', 'claude-chat.css', 'claude-chat-dark.css') {
    [IO.File]::Copy((Join-Path $PSScriptRoot "themes/$file"), (Join-Path $themeDir $file), $true)
}
$projectsDir = Join-Path $ConfigDir 'plugins/claude-projects'
[IO.Directory]::CreateDirectory($projectsDir) | Out-Null
foreach ($file in 'host.luau', 'window.luau', 'plugin.toml') {
    [IO.File]::Copy((Join-Path $PSScriptRoot "tern-projects/$file"), (Join-Path $projectsDir $file), $true)
}
if (-not $OmpAgentDir) {
    if ($env:PI_CODING_AGENT_DIR) { $OmpAgentDir = $env:PI_CODING_AGENT_DIR }
    elseif ($env:PI_CONFIG_DIR) { $OmpAgentDir = Join-Path $env:PI_CONFIG_DIR 'agent' }
    else { $OmpAgentDir = Join-Path $HOME '.omp/agent' }
}
$extensionDir = Join-Path $OmpAgentDir 'extensions'
[IO.Directory]::CreateDirectory($extensionDir) | Out-Null
[IO.File]::Copy((Join-Path $PSScriptRoot 'claude-effort.ts'), (Join-Path $extensionDir 'tern-claude-effort.ts'), $true)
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
Write-Output "Installed Claude $Workspace themes and workspace settings in $ConfigDir. Restart Tern or run Reload settings."
