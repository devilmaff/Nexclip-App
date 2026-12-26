# Creates a Windows Start Menu shortcut for NEXCLIP so it appears in Start search.
param(
  [switch]$IncludeDesktop
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $scriptDir
$releaseDir = Join-Path $repoRoot "windows_app\build\windows\x64\runner\Release"
$exePath = Join-Path $releaseDir "nexclip.exe"

if (-not (Test-Path $exePath)) {
  throw "nexclip.exe not found at $exePath. Run 'flutter build windows --release' first."
}

$wsh = New-Object -ComObject WScript.Shell
$startMenuDir = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs"
$startShortcutPath = Join-Path $startMenuDir "NEXCLIP.lnk"

$shortcut = $wsh.CreateShortcut($startShortcutPath)
$shortcut.TargetPath = $exePath
$shortcut.WorkingDirectory = $releaseDir
$shortcut.IconLocation = "$exePath,0"
$shortcut.Description = "NEXCLIP - Your Clipboard. Everywhere."
$shortcut.Save()

Write-Output "Created Start Menu shortcut: $startShortcutPath"

if ($IncludeDesktop) {
  $desktopPath = [Environment]::GetFolderPath("Desktop")
  $desktopShortcutPath = Join-Path $desktopPath "NEXCLIP.lnk"
  $dShortcut = $wsh.CreateShortcut($desktopShortcutPath)
  $dShortcut.TargetPath = $exePath
  $dShortcut.WorkingDirectory = $releaseDir
  $dShortcut.IconLocation = "$exePath,0"
  $dShortcut.Description = "NEXCLIP - Your Clipboard. Everywhere."
  $dShortcut.Save()
  Write-Output "Created Desktop shortcut: $desktopShortcutPath"
}
