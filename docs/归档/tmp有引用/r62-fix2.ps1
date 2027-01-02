$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r61\mpv-player'
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$log=Join-Path $root '_tmp\r62fix2.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$pipe='sm-fix2'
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
Msg 'script-message help false'
Start-Sleep -Milliseconds 250
Msg 'script-message click goto-prompt'
Start-Sleep -Milliseconds 500
Shot 'r62-goto-a.png'
Msg 'keypress /'
Start-Sleep -Milliseconds 500
Shot 'r62-goto-search-prompt.png'
Msg 'keypress 3'
Start-Sleep -Milliseconds 200
Msg 'keypress enter'
Start-Sleep -Milliseconds 500
Shot 'r62-goto-filtered.png'
Msg 'keypress esc'
Start-Sleep -Milliseconds 400
Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
