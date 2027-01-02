param(
    [string]$Pkg = 'C:\Users\Frisk\Documents\Source_Marker_United\source-marker-united-1.2.0-alpha-r46',
    [string]$Media = 'C:\Users\Frisk\Documents\Source_Marker_United\reference\标尺素材-30s-30fps.mp4',
    [string]$Geom = '1280x720+40+60',
    [string]$Keys = '',
    [int]$HoldMs = 1200
)
$ErrorActionPreference = 'Stop'
$cs = @"
using System;
using System.Runtime.InteropServices;
public class DragKeys {
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
}
"@
Add-Type -TypeDefinition $cs

$tmp = Join-Path $Pkg '..\_tmp'
$log = Join-Path $tmp 'r484.log'
if (Test-Path $log) { Remove-Item $log -Force }
Get-Process mpv -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 600

$exe = Join-Path $Pkg 'mpv-player\mpv.exe'
$argLine = '--force-window=yes --geometry=' + $Geom + ' --keep-open=yes --pause=yes --msg-level=all=v --log-file="' + $log + '" "' + $Media + '"'
Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c start "" "' + $exe + '" ' + $argLine) -NoNewWindow
Start-Sleep -Seconds 8
$proc = Get-Process mpv -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $proc) { throw 'mpv not started' }
$h = $proc.MainWindowHandle
[DragKeys]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 900

function Tap-Key([string]$spec) {
    $parts = $spec.Split('+')
    $mods = @()
    foreach ($p in $parts[0..($parts.Count-2)]) {
        if ($p -eq 'Alt') { $mods += 0x12 } elseif ($p -eq 'Ctrl') { $mods += 0x11 } elseif ($p -eq 'Shift') { $mods += 0x10 }
    }
    $name = $parts[$parts.Count-1]
    if ($name -match '^F(\d+)$') { $vk = 0x6F + [int]$Matches[1] } else { $vk = [int][char]$name.ToUpper() }
    foreach ($m in $mods) { [DragKeys]::keybd_event($m, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 40 }
    [DragKeys]::keybd_event($vk, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 70
    [DragKeys]::keybd_event($vk, 0, 2, [UIntPtr]::Zero); Start-Sleep -Milliseconds 40
    foreach ($m in $mods) { [DragKeys]::keybd_event($m, 0, 2, [UIntPtr]::Zero); Start-Sleep -Milliseconds 30 }
    Start-Sleep -Milliseconds 250
}

if ($Keys) {
    foreach ($k in $Keys.Split(',')) { if ($k.Trim()) { Write-Output ('key: ' + $k.Trim()); Tap-Key $k.Trim() } }
}
Start-Sleep -Milliseconds $HoldMs
Get-Process mpv -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 400
Get-Content $log -Encoding UTF8 | Select-String 'pan ju|面板几何|面板拖动|拒绝' | ForEach-Object { $_.Line }
