param(
    [string]$Pkg = 'C:\Users\Frisk\Documents\Source_Marker_United\source-marker-united-1.2.0-alpha-r46',
    [string]$Media = 'C:\Users\Frisk\Documents\Source_Marker_United\reference\标尺素材-30s-30fps.mp4'
)
$ErrorActionPreference = 'Stop'
$cs = @"
using System;
using System.Runtime.InteropServices;
public class HovKeys {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hWnd, ref POINT p);
  public static int[] ClientOrigin(IntPtr hWnd) { POINT p; p.X=0; p.Y=0; ClientToScreen(hWnd, ref p); return new int[]{p.X, p.Y}; }
  public static void Chord(byte mod, byte vk) { keybd_event(mod,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(60); keybd_event(vk,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(90); keybd_event(vk,0,2,UIntPtr.Zero); System.Threading.Thread.Sleep(40); keybd_event(mod,0,2,UIntPtr.Zero); }
}
"@
Add-Type -TypeDefinition $cs

$tmp = Join-Path $Pkg '..\_tmp'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
Get-ChildItem $tmp -Filter 'mpv-shot*.png' -ErrorAction SilentlyContinue | Remove-Item -Force
Get-Process mpv -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 600

$exe = Join-Path $Pkg 'mpv-player\mpv.exe'
$argLine = '--force-window=yes --keep-open=yes --pause=yes --screenshot-format=png --screenshot-dir="' + $tmp + '" --msg-level=all=v "' + $Media + '"'
Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c start "" "' + $exe + '" ' + $argLine) -NoNewWindow
Start-Sleep -Seconds 9
$proc = Get-Process mpv -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $proc) { throw 'mpv 没起来' }
$h = $proc.MainWindowHandle
[HovKeys]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 800
$org = [HovKeys]::ClientOrigin($h)
$R = 1.75
function Move-Osd([double]$ox, [double]$oy) {
    [HovKeys]::SetCursorPos([int]($org[0] + $ox / $R), [int]($org[1] + $oy / $R)) | Out-Null
}
function Shoot {
    [HovKeys]::Chord(0x11, 0x53)
    Start-Sleep -Milliseconds 1800
}
Write-Output '--- 悬停「打标记」---'
Move-Osd 66 490
Start-Sleep -Milliseconds 900
Shoot
Write-Output '--- 抓起（拖动中）---'
[HovKeys]::Chord(0x12, 0x72)
Start-Sleep -Milliseconds 900
Shoot
Get-Process mpv -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 500
Get-ChildItem $tmp -Filter 'mpv-shot*.png' | Sort-Object LastWriteTime | ForEach-Object { $_.FullName }
