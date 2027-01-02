$ErrorActionPreference='Stop'
Add-Type @"
using System; using System.Runtime.InteropServices;
public class W8 {
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint f,UIntPtr e);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
}
"@
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r61\mpv-player'
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$log=Join-Path $root '_tmp\r62type.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$pipe='sm-type'
$msg=Join-Path $root 'tools\mpv-msg.ps1'
function Msg([string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 200 | Out-Null }
function Shot([string]$name) {
  $o=Join-Path $root ('_tmp\' + $name)
  Remove-Item -LiteralPath $o -Force -ErrorAction SilentlyContinue
  & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages ('screenshot-to-file '+$o+' window') -WaitMs 300 | Out-Null
  Start-Sleep -Milliseconds 120
  Write-Output ($name + ' ' + (Test-Path -LiteralPath $o))
}
$arg='--force-window=yes --geometry=1280x720 --pause --save-position-on-quit=no --start=3 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" --msg-level=all=v "'+$clip+'"'
$psi=New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName=(Join-Path $pkg 'mpv.exe'); $psi.Arguments=$arg; $psi.WorkingDirectory=$pkg; $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
$p=[System.Diagnostics.Process]::Start($psi)
Start-Sleep -Milliseconds 2500
$p.Refresh(); $h=$p.MainWindowHandle
[W8]::SetForegroundWindow($h) | Out-Null
Msg 'script-message help false'
Start-Sleep -Milliseconds 300
Msg 'set_property time-pos 5'
Start-Sleep -Milliseconds 250
Msg 'script-message add alpha'
Start-Sleep -Milliseconds 300
Msg 'set_property time-pos 8'
Start-Sleep -Milliseconds 250
Msg 'script-message add beta'
Start-Sleep -Milliseconds 300
Msg 'set_property time-pos 13'
Start-Sleep -Milliseconds 250
Msg 'script-message add gamma'
Start-Sleep -Milliseconds 300
Msg 'script-message tl-sel'
Msg 'script-message click goto-prompt'
Start-Sleep -Milliseconds 500
Shot 'r62type-0-list.png'
function Key([byte]$vk,[byte]$sc) { [W8]::keybd_event($vk,$sc,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 40; [W8]::keybd_event($vk,$sc,2,[UIntPtr]::Zero); Start-Sleep -Milliseconds 120 }
Key 0x35 0x06
Start-Sleep -Milliseconds 300
Shot 'r62type-1-typed5.png'
Key 0x08 0x0E
Start-Sleep -Milliseconds 300
Key 0x42 0x30
Start-Sleep -Milliseconds 300
Shot 'r62type-2-typedb.png'
Key 0x08 0x0E
Start-Sleep -Milliseconds 200
Msg 'keypress esc'
Start-Sleep -Milliseconds 400
Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
