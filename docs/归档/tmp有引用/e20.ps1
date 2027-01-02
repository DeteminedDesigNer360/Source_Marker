$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$msg=Join-Path $root 'tools\mpv-msg.ps1'
$log=Join-Path $root '_tmp\e20.log'
$pipe='sm-e20'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
Get-Process -Name mpv -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch {} }
Start-Sleep -Milliseconds 400
$clip='E:\OBS_Recorder\2026-12-27 21-19-35.mkv'
$arg='--vo=null --ao=null --pause --save-position-on-quit=no --start=0 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" "'+$clip+'"'
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = (Join-Path $pkg 'mpv.exe')
$psi.Arguments = $arg
$psi.WorkingDirectory = $pkg
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$p = [System.Diagnostics.Process]::Start($psi)
Start-Sleep -Seconds 8
function Msg([string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 300 | Out-Null }
Msg 'script-message goto 19'
Start-Sleep -Milliseconds 1500
Msg 'script-message next'
Start-Sleep -Milliseconds 1800
Msg 'script-message next'
Start-Sleep -Milliseconds 1800
Msg 'script-message next'
Start-Sleep -Milliseconds 1800
Msg 'script-message prev'
Start-Sleep -Milliseconds 1500
Msg 'script-message next'
Start-Sleep -Milliseconds 1500
Msg 'quit'
Start-Sleep -Milliseconds 800
if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch {} }
Write-Output 'e20 run done'
