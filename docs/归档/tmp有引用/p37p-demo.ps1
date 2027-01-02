$ErrorActionPreference='Stop'
$root='C:\Users\Frisk\Documents\Source_Marker_United'
$pkg=Join-Path $root 'source-marker-united-1.2.0-alpha-r60\mpv-player'
$pc=Join-Path $pkg 'portable_config'
$ui=Join-Path $pc 'source-markers-ui.json'
$bk=Join-Path $root '_tmp\ui-before-p37p.json'
if (-not (Test-Path $bk)) { Copy-Item $ui $bk -Force }
$sc=Join-Path $root 'reference\标尺素材-30s-30fps.mp4.mpv-autosave.json'
$scbk=Join-Path $root '_tmp\sidecar-before-p37p.json'
$hadSc = Test-Path -LiteralPath $sc
if ($hadSc -and -not (Test-Path $scbk)) { Copy-Item -LiteralPath $sc $scbk -Force }
$pipe='sm-p37p'
$log=Join-Path $root '_tmp\p37p-demo.log'
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
$clip=Join-Path $root 'reference\标尺素材-30s-30fps.mp4'
$arg='--force-window=yes --geometry=1600x900 --pause --save-position-on-quit=no --start=1 --input-ipc-server=\\.\pipe\'+$pipe+' --log-file="'+$log+'" "'+$clip+'"'
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = (Join-Path $pkg 'mpv.exe')
$psi.Arguments = $arg
$psi.WorkingDirectory = $pkg
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$p = [System.Diagnostics.Process]::Start($psi)
Start-Sleep -Seconds 3
$msg=Join-Path $root 'tools\mpv-msg.ps1'
function Msg([string]$m) { & powershell -NoProfile -ExecutionPolicy Bypass -File $msg -Pipe $pipe -Messages $m -WaitMs 250 | Out-Null }
Msg 'script-message clear'
Start-Sleep -Milliseconds 300
Msg 'script-message tl-goto 0100'
Start-Sleep -Milliseconds 300
Msg 'script-message add hello'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-set 5 10'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-sel'
Msg 'script-message tl-hit-ov -0.5'
Start-Sleep -Milliseconds 550
Msg 'script-message tl-sel'
Msg 'script-message tl-hit-ov -0.5'
Start-Sleep -Milliseconds 550
Msg 'script-message tl-sel'
Msg 'script-message tl-hit-ov 1.5'
Start-Sleep -Milliseconds 550
Msg 'script-message tl-sel'
Msg 'script-message tl-hit-ov 1.5'
Start-Sleep -Milliseconds 550
Msg 'script-message tl-sel'
Msg 'script-message tl-set 0.3 5.3'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-hit-ov -0.5'
Start-Sleep -Milliseconds 550
Msg 'script-message tl-sel'
Msg 'script-message tl-hit-ov -0.5'
Start-Sleep -Milliseconds 550
Msg 'script-message tl-sel'
Msg 'script-message tl-set 25 30'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-hit-ov 1.5'
Start-Sleep -Milliseconds 550
Msg 'script-message tl-sel'
Msg 'script-message tl-set 5 10'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-hit-ov 0'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
Msg 'script-message tl-hit-ov 0'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-set 5 10'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-hit-ov 0.5'
Start-Sleep -Milliseconds 500
Msg 'script-message tl-sel'
Msg 'script-message tl-hit-ov 0.5'
Start-Sleep -Milliseconds 400
Msg 'script-message tl-set 0 30'
Start-Sleep -Milliseconds 400
Msg 'quit'
Start-Sleep -Seconds 2
Copy-Item $bk $ui -Force
if ($hadSc) { Copy-Item $scbk $sc -Force } else { Remove-Item -LiteralPath $sc -Force -ErrorAction SilentlyContinue }
Write-Output 'p37p demo done'
