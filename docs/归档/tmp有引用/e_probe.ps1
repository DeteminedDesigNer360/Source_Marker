
$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r61\mpv-player'
$log=Join-Path $root '_tmp\e-probe.log'
$plog=Join-Path $root '_tmp\e-probe-mpv.log'
Remove-Item $log -Force -ErrorAction SilentlyContinue
Remove-Item $plog -Force -ErrorAction SilentlyContinue
$pipe='sm-e'
$script = Join-Path $root '_tmp\e-probe.lua'
$clip = Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$arg = '--force-window=yes --geometry=640x400 --pause --load-scripts=no --osc=yes --input-ipc-server=\\.\pipe\' + $pipe + ' --log-file="' + $plog + '" --script="' + $script + '" "' + $clip + '"'
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = (Join-Path $pkg 'mpv.exe')
$psi.Arguments = $arg
$psi.WorkingDirectory = $pkg
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$p = [System.Diagnostics.Process]::Start($psi)
Start-Sleep -Seconds 3
$msg = Join-Path $root 'tools\mpv-msg.ps1'
function Msg([string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 400 | Out-Null }
Msg 'script-message e-info'
Msg 'script-message e-osc no'
Msg 'script-message e-info'
Msg 'script-message e-osc yes'
Msg 'script-message e-info'
Msg 'script-message e-vis never'
Msg 'script-message e-info'
Msg 'script-message e-vis auto'
Msg 'script-message e-info'
Msg 'script-message e-select'
Start-Sleep -Milliseconds 500
Msg 'keypress ENTER'
Start-Sleep -Milliseconds 500
Msg 'script-message e-select'
Start-Sleep -Milliseconds 500
Msg 'keypress ESC'
Start-Sleep -Milliseconds 500
Msg 'script-message e-get'
Start-Sleep -Milliseconds 500
Msg 'keypress ENTER'
Start-Sleep -Milliseconds 500
Msg 'script-message e-get'
Start-Sleep -Milliseconds 500
Msg 'keypress ESC'
Start-Sleep -Milliseconds 500
Msg 'script-message e-get'
Start-Sleep -Milliseconds 500
Msg 'keypress a'
Msg 'keypress ENTER'
Start-Sleep -Milliseconds 500
try { Stop-Process -Id $p.Id -Force } catch {}
Write-Output '--- probe log'
if (Test-Path $log) { Get-Content $log | Write-Output }
Write-Output '--- mpv log (osc/input lines)'
if (Test-Path $plog) { Select-String -Path $plog -Pattern 'osc|mp.input|select' | Select-Object -First 30 | ForEach-Object { $_.Line } }
