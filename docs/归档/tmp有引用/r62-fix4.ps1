$ErrorActionPreference='Stop'
Add-Type @"
using System; using System.Runtime.InteropServices;
public class W7 {
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint f,UIntPtr e);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
}
"@
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r61\mpv-player'
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$log=Join-Path $root '_tmp\r62fix4.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$pipe='sm-fix4'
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
$org=New-Object W7+POINT; [W7]::ClientToScreen($h,[ref]$org) | Out-Null
$cr=New-Object W7+RECT; [W7]::GetClientRect($h,[ref]$cr) | Out-Null
$sc=[double]$cr.R/1280.0
[W7]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 200
Msg 'script-message help false'
Start-Sleep -Milliseconds 300
function Pto($x,$y) { [W7]::SetCursorPos($org.X + [int]($x*$sc), $org.Y + [int]($y*$sc)) | Out-Null }
Write-Output 'step1 hover before alt'
Pto 221 600; Start-Sleep -Milliseconds 350
Pto 221 690; Start-Sleep -Milliseconds 450
Write-Output 'step2 alt tap'
[W7]::keybd_event(0x12,0x38,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 70; [W7]::keybd_event(0x12,0x38,2,[UIntPtr]::Zero)
Start-Sleep -Milliseconds 400
Write-Output 'step3 hover after alt tap'
Pto 221 600; Start-Sleep -Milliseconds 350
Pto 250 690; Start-Sleep -Milliseconds 450
Pto 300 600; Start-Sleep -Milliseconds 350
Pto 330 690; Start-Sleep -Milliseconds 450
Write-Output 'step4 goto list + type'
Msg 'script-message click goto-prompt'
Start-Sleep -Milliseconds 500
Shot 'r62-goto-typed0.png'
[W7]::keybd_event(0x33,0x04,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 50; [W7]::keybd_event(0x33,0x04,2,[UIntPtr]::Zero)
Start-Sleep -Milliseconds 450
Shot 'r62-goto-typed3.png'
Msg 'keypress esc'
Start-Sleep -Milliseconds 400
Write-Output 'step5 drag title row'
Msg 'script-message panel-grab'
Start-Sleep -Milliseconds 500
Shot 'r62-drag-title.png'
Msg 'script-message panel-grab'
Start-Sleep -Milliseconds 400
Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
