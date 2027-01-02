$ErrorActionPreference='Stop'
Add-Type @"
using System; using System.Runtime.InteropServices;
public class W3 {
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint dx,uint dy,uint d,UIntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint f,UIntPtr e);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
}
"@
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r61\mpv-player'
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$log=Join-Path $root '_tmp\r62fix1.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$pipe='sm-fix1'
$msg=Join-Path $root 'tools\mpv-msg.ps1'
function Msg([string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 200 | Out-Null }
$arg='--force-window=yes --geometry=1280x720 --pause --save-position-on-quit=no --start=3 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" --msg-level=all=v "'+$clip+'"'
$psi=New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName=(Join-Path $pkg 'mpv.exe'); $psi.Arguments=$arg; $psi.WorkingDirectory=$pkg; $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
$p=[System.Diagnostics.Process]::Start($psi)
Start-Sleep -Milliseconds 2500
$p.Refresh(); $h=$p.MainWindowHandle
if ($h -eq [IntPtr]::Zero) { $h=(Get-Process -Name mpv | Select-Object -First 1).MainWindowHandle }
$org=New-Object W3+POINT; [W3]::ClientToScreen($h,[ref]$org) | Out-Null
$cr=New-Object W3+RECT; [W3]::GetClientRect($h,[ref]$cr) | Out-Null
$sc = [double]$cr.R / 1280.0
Write-Output ("origin=" + $org.X + "," + $org.Y + " client=" + $cr.R + "x" + $cr.B + " scale=" + $sc)
[W3]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 200
Msg 'script-message help false'
Start-Sleep -Milliseconds 250

$st1 = Join-Path $root '_tmp\r62fix-state1.json'
Msg ('script-message ui-state ' + $st1)
Start-Sleep -Milliseconds 400
$j1 = Get-Content -LiteralPath $st1 -Raw -Encoding UTF8 | ConvertFrom-Json
$btns = $j1.ui.buttons
function BtnOf($list,$n) { return $list | Where-Object { $_.name -eq $n } | Select-Object -First 1 }
function MoveTo($b) { [W3]::SetCursorPos($org.X + [int](($b.x + $b.w/2)*$sc), $org.Y + [int](($b.y + $b.h/2)*$sc)) | Out-Null }
function Click() { [W3]::mouse_event(2,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 60; [W3]::mouse_event(4,0,0,0,[UIntPtr]::Zero) }
$tl = BtnOf $btns 'toggle-list'
Write-Output ("toggle-list at " + $tl.x + "," + $tl.y + "," + $tl.w + "," + $tl.h)
MoveTo $tl; Start-Sleep -Milliseconds 200; MoveTo $tl; Start-Sleep -Milliseconds 300
[W3]::keybd_event(0x12,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 150
Click
Start-Sleep -Milliseconds 400
[W3]::keybd_event(0x12,0,2,[UIntPtr]::Zero)
Start-Sleep -Milliseconds 400
Msg 'keypress esc'
Start-Sleep -Milliseconds 400
# 进入编辑态：time-pos=3 然后按 m（同帧已有标记 → 编辑）
Msg 'set_property time-pos 3.0'
Start-Sleep -Milliseconds 300
Msg 'keypress m'
Start-Sleep -Milliseconds 600
$st2 = Join-Path $root '_tmp\r62fix-state2.json'
Msg ('script-message ui-state ' + $st2)
Start-Sleep -Milliseconds 400
$j2 = Get-Content -LiteralPath $st2 -Raw -Encoding UTF8 | ConvertFrom-Json
$eb = $j2.ui.buttons
Write-Output ("edit buttons: " + (($eb | ForEach-Object { $_.name }) -join ','))
$b1 = BtnOf $eb 'edit-back1'
if ($b1) {
  Write-Output ("click edit-back1 at " + $b1.x + "," + $b1.y)
  MoveTo $b1; Start-Sleep -Milliseconds 200; MoveTo $b1; Start-Sleep -Milliseconds 300
  Click; Start-Sleep -Milliseconds 500
  $c2 = BtnOf $eb 'edit-c2'
  MoveTo $c2; Start-Sleep -Milliseconds 200; MoveTo $c2; Start-Sleep -Milliseconds 300; Click; Start-Sleep -Milliseconds 400
  # hover 删除 看 ASS
  Msg 'script-message hover edit-delete'
  Start-Sleep -Milliseconds 300
  $st3 = Join-Path $root '_tmp\r62fix-state3.json'
  Msg ('script-message ui-state ' + $st3)
  Start-Sleep -Milliseconds 350
  $hit = Select-String -LiteralPath $st3 -Pattern '782828'
  Write-Output ("ass has 782828: " + [bool]$hit)
  Msg 'script-message hover none'
  Start-Sleep -Milliseconds 200
  $cm = BtnOf $eb 'edit-commit'
  MoveTo $cm; Start-Sleep -Milliseconds 200; MoveTo $cm; Start-Sleep -Milliseconds 300; Click; Start-Sleep -Milliseconds 500
  $st4 = Join-Path $root '_tmp\r62fix-state4.json'
  Msg ('script-message ui-state ' + $st4)
  Start-Sleep -Milliseconds 400
  $j4 = Get-Content -LiteralPath $st4 -Raw -Encoding UTF8 | ConvertFrom-Json
  Write-Output ("after commit buttons: " + (($j4.ui.buttons | ForEach-Object { $_.name }) -join ',').Substring(0,60))
}
Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
