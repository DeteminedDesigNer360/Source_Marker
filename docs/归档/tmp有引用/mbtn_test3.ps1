$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r61\mpv-player'
Get-Process -Name mpv -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch {} }
Start-Sleep -Milliseconds 400
Remove-Item -LiteralPath (Join-Path $root '_tmp\mbtn-probe.log') -Force -ErrorAction SilentlyContinue
$pipe='sm-mbtn'
$log=Join-Path $root '_tmp\mbtn-test.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$arg='--force-window=yes --geometry=640x400 --pause --save-position-on-quit=no --start=1 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" --script="'+(Join-Path $root '_tmp\mbtn_probe.lua')+'" "'+$clip+'"'
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = (Join-Path $pkg 'mpv.exe'); $psi.Arguments = $arg; $psi.WorkingDirectory = $pkg
$psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
$p=[System.Diagnostics.Process]::Start($psi)
Start-Sleep -Seconds 4
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class M3 {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT pt);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  public struct POINT { public int X,Y; }
}
"@
$h = $p.MainWindowHandle
$pt = New-Object M3+POINT; $pt.X = 200; $pt.Y = 150
[M3]::ClientToScreen($h, [ref]$pt) | Out-Null
[M3]::SetCursorPos($pt.X, $pt.Y) | Out-Null
[M3]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 500
function LD() { [M3]::mouse_event(2,0,0,0,[UIntPtr]::Zero) }
function LU() { [M3]::mouse_event(4,0,0,0,[UIntPtr]::Zero) }
function Click() { LD; Start-Sleep -Milliseconds 40; LU; Start-Sleep -Milliseconds 600 }
function Hold([byte]$vk) { [M3]::keybd_event($vk, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 120 }
function Release([byte]$vk) { [M3]::keybd_event($vk, 0, 2, [UIntPtr]::Zero); Start-Sleep -Milliseconds 150 }
Write-Output 'plain click'; Click
Write-Output 'alt click'; Hold 0x12; Click; Release 0x12
Write-Output 'ctrl click'; Hold 0x11; Click; Release 0x11
Write-Output 'shift click'; Hold 0x10; Click; Release 0x10
Write-Output 'alt dbl (within 300ms)'; Hold 0x12
LD; Start-Sleep -Milliseconds 40; LU; Start-Sleep -Milliseconds 160; LD; Start-Sleep -Milliseconds 40; LU
Release 0x12; Start-Sleep -Milliseconds 600
Write-Output 'plain dbl'; LD; Start-Sleep -Milliseconds 40; LU; Start-Sleep -Milliseconds 160; LD; Start-Sleep -Milliseconds 40; LU; Start-Sleep -Milliseconds 600
Write-Output 'alt wheel'; Hold 0x12; [M3]::mouse_event(0x0800,0,0,120,[UIntPtr]::Zero); Start-Sleep -Milliseconds 200; Release 0x12
Write-Output 'plain wheel'; [M3]::mouse_event(0x0800,0,0,120,[UIntPtr]::Zero); Start-Sleep -Milliseconds 200
Start-Sleep -Milliseconds 300
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tools\mpv-msg.ps1') -Pipe $pipe -Messages 'quit' -WaitMs 300 | Out-Null
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Write-Output 'done'
